import AuthenticationServices
import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    var user: AuthResponse?
    /// Flint Pro, set by `tracksPro`. Nil until the server has answered.
    var pro: ProStatus?
    var posts: [Post] = []
    var showAuth: Bool = false
    /// The sign-in sheet opens on Register when the tour asks for a new account.
    var authStartsOnRegister = false
    var isLoading: Bool = false
    var isFeedLoading: Bool = false
    var error: String?
    var errorBanner: String?
    var comments: [String: [Comment]] = [:]

    var isLoggedIn: Bool { user != nil }

    private(set) var votingPostIds: Set<String> = []

    private static let userCacheKey = "spark_auth_user"
    private var lastVoteTimes: [String: Date] = [:]
    private let voteDebounceInterval: TimeInterval = 0.5

    private var unauthorizedObserver: (any NSObjectProtocol)?

    let api: SparkAPIProtocol

    init(api: SparkAPIProtocol = SparkAPI.shared) {
        self.api = api
        restoreSession()
        observeUnauthorized()
    }

    private func observeUnauthorized() {
        unauthorizedObserver = NotificationCenter.default.addObserver(
            forName: SparkAPI.unauthorizedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleUnauthorized()
            }
        }
    }

    private func handleUnauthorized() {
        api.clearToken()
        KeychainHelper.delete(key: Self.userCacheKey)
        user = nil
        for i in posts.indices { posts[i].myVote = 0 }  // the feed is public, so it stays
        errorBanner = "You were signed out. Sign in again to vote and build."
    }

    func login(username: String, password: String) async {
        await authenticate {
            try await self.api.login(username: username, password: password)
        }
    }

    func register(username: String, email: String?, password: String) async {
        await authenticate {
            try await self.api.register(username: username, email: email, password: password)
        }
    }

    func handleAppleSignIn(result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let err):
            // Closing Apple's sheet is a choice, not an error.
            if (err as? ASAuthorizationError)?.code == .canceled { return }
            // Apple's own text is only an error number, often because the device has no Apple Account. App Review rejected Kernel over it.
            error = "Sign in with Apple isn't available on this device right now. Use your username and password instead."
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential else { return }
            guard let tokenData = cred.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                error = "Apple did not return an identity token."
                return
            }
            await authenticate {
                try await self.api.appleSignIn(
                    identityToken: identityToken,
                    givenName: cred.fullName?.givenName,
                    familyName: cred.fullName?.familyName,
                    email: cred.email
                )
            }
        }
    }

    func logout() {
        api.clearToken()
        KeychainHelper.delete(key: Self.userCacheKey)
        user = nil
        for i in posts.indices { posts[i].myVote = 0 }  // the feed is public, so it stays
        errorBanner = nil
    }

    func deleteAccount() async -> Bool {
        do {
            try await api.deleteAccount()
            logout()
            return true
        } catch {
            errorBanner = error.localizedDescription
            return false
        }
    }

    func loadPosts() async {
        isFeedLoading = true
        do {
            posts = try await api.fetchPosts()
            errorBanner = nil
        } catch let apiError as APIError where apiError == .unauthorized {
            // handled by notification observer
        } catch {
            errorBanner = error.localizedDescription
        }
        isFeedLoading = false
    }

    @discardableResult
    func createPost(title: String, content: String, category: String, linkedRepo: String? = nil) async throws -> Post {
        let post = try await api.createPost(title: title, content: content, category: category, linkedRepo: linkedRepo)
        posts.insert(post, at: 0)
        return post
    }

    func requestEnrichment(postId: String) async {
        do {
            try await api.requestEnrichment(postId: postId)
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func exportPostURL(postId: String) -> URL {
        URL(string: "https://flint.jaybulb.com/api/ai?type=notes&id=\(postId)")!
    }

    func fetchIdeaBases() async throws -> [IdeaBase] {
        try await api.fetchIdeaBases()
    }

    func createIdeaBase(topic: String, description: String? = nil) async throws -> IdeaBase {
        try await api.createIdeaBase(topic: topic, description: description)
    }


    func deletePost(id: String) async throws {
        try await api.deletePost(id: id)
        posts.removeAll { $0.id == id }
    }

    func vote(postId: String, type: String) async {
        let now = Date()
        if let last = lastVoteTimes[postId], now.timeIntervalSince(last) < voteDebounceInterval {
            return
        }
        lastVoteTimes[postId] = now

        guard !votingPostIds.contains(postId) else { return }
        votingPostIds.insert(postId)

        // Same rules as the server: the same arrow again takes the vote back,
        // the other arrow switches it.
        let before = posts.first { $0.id == postId }
        if let idx = posts.firstIndex(where: { $0.id == postId }) {
            let prev = posts[idx].myVote ?? 0
            let v = type == "up" ? 1 : -1
            let mine = prev == v ? 0 : v
            posts[idx].score += mine - prev
            posts[idx].myVote = mine
        }

        do {
            try await api.vote(postId: postId, type: type)
        } catch let apiError as APIError where apiError == .unauthorized {
            undoVote(before)
        } catch {
            undoVote(before)
            self.errorBanner = error.localizedDescription
        }

        votingPostIds.remove(postId)
    }

    func loadComments(postId: String) async {
        do {
            comments[postId] = try await api.fetchComments(postId: postId)
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func addComment(postId: String, content: String) async throws {
        let comment = try await api.addComment(postId: postId, content: content)
        comments[postId, default: []].append(comment)
    }

    /// Puts back one idea's score, leaving alone a feed that reloaded meanwhile.
    private func undoVote(_ before: Post?) {
        guard let before, let i = posts.firstIndex(where: { $0.id == before.id }) else { return }
        posts[i].score = before.score
        posts[i].myVote = before.myVote
    }

    func dismissError() {
        errorBanner = nil
    }

    // MARK: - Private

    private func restoreSession() {
        guard let token = api.loadToken(), !token.isEmpty else { return }
        guard let data = KeychainHelper.load(key: Self.userCacheKey),
              let saved = try? JSONDecoder().decode(AuthResponse.self, from: data) else { return }
        user = saved
    }

    private func authenticate(_ action: () async throws -> AuthResponse) async {
        isLoading = true
        error = nil
        do {
            let auth = try await action()
            user = auth
            persistUser(auth)
            showAuth = false
            await loadPosts()
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    private func persistUser(_ auth: AuthResponse) {
        if let data = try? JSONEncoder().encode(auth) {
            KeychainHelper.save(key: Self.userCacheKey, data: data)
        }
    }
}
