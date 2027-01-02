import AuthenticationServices
import Foundation
import LocalAuthentication
import Observation

@MainActor
@Observable
final class AppState {
    private enum BiometricConstants {
        static let savedUsernameKey = "spark_saved_username"
    }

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
    var commentCounts: [String: Int] = [:]
    var isLoadingComments: Bool = false
    var sortMode: SortMode = .new

    enum SortMode: String, CaseIterable {
        case new = "New"
        case hot = "Top"
    }

    var isLoggedIn: Bool { user != nil }

    private(set) var votingPostIds: Set<String> = []

    private static let userCacheKey = "spark_auth_user"
    private var lastVoteTimes: [String: Date] = [:]
    private let voteDebounceInterval: TimeInterval = 0.5

    private var unauthorizedObserver: (any NSObjectProtocol)?

    let api: SparkAPIProtocol

    init(api: SparkAPIProtocol = SparkAPI.shared) {
        self.api = api
        if CommandLine.arguments.contains("UITEST_SNAPSHOT") {
            user = AuthResponse(token: "preview-token", username: "gemma", userId: "preview-user")
        } else {
            restoreSession()
        }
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
        } onSuccess: {
            self.saveBiometricCredentials(username: username, password: password)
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

    func register(username: String, email: String?, password: String) async {
        await authenticate {
            try await self.api.register(username: username, email: email, password: password)
        } onSuccess: {
            self.saveBiometricCredentials(username: username, password: password)
        }
    }

    func logout() {
        api.clearToken()
        KeychainHelper.delete(key: Self.userCacheKey)
        clearBiometricCredentials()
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

    func biometricBiometryType() -> LABiometryType {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return .none
        }
        return context.biometryType
    }

    func hasSavedBiometricCredentials() -> Bool {
        guard let username = UserDefaults.standard.string(forKey: BiometricConstants.savedUsernameKey) else {
            return false
        }
        return KeychainHelper.load(key: username) != nil
    }

    func biometricLogin() async {
        error = nil

        let context = LAContext()
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Sign in to Flint")
            guard let credentials = loadBiometricCredentials() else {
                error = "No saved credentials found"
                return
            }
            await login(username: credentials.username, password: credentials.password)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadPosts() async {
        isFeedLoading = true
        do {
            posts = try await api.fetchPosts()
            errorBanner = nil
            await loadCommentCounts()
        } catch let apiError as APIError where apiError == .unauthorized {
            // handled by notification observer
        } catch {
            errorBanner = error.localizedDescription
        }
        isFeedLoading = false
    }

    func createPost(title: String, content: String, category: String, linkedRepo: String? = nil) async throws {
        let post = try await api.createPost(title: title, content: content, category: category, linkedRepo: linkedRepo)
        posts.insert(post, at: 0)
    }

    func requestEnrichment(postId: String) async throws {
        try await api.requestEnrichment(postId: postId)
        await loadPosts()
    }

    func exportPostURL(postId: String) -> URL {
        URL(string: "https://flint.jaybulb.com/api/ai?type=notes&id=\(postId)")!
    }

    func deletePost(id: String) async throws {
        try await api.deletePost(id: id)
        posts.removeAll { $0.id == id }
    }

    func vote(postId: String, type: String) async {
        // Debounce rapid taps
        let now = Date()
        if let last = lastVoteTimes[postId], now.timeIntervalSince(last) < voteDebounceInterval {
            return
        }
        lastVoteTimes[postId] = now

        guard !votingPostIds.contains(postId) else { return }
        votingPostIds.insert(postId)

        // Optimistic update, same rules as the server: the same arrow again takes
        // the vote back, the other arrow switches it.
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
            // Revert optimistic update
            undoVote(before)
            self.errorBanner = error.localizedDescription
        }

        votingPostIds.remove(postId)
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

    // MARK: - Comments

    func loadComments(postId: String) async {
        isLoadingComments = true
        do {
            let result = try await api.fetchComments(postId: postId)
            comments[postId] = result
            commentCounts[postId] = result.count
        } catch {
            errorBanner = error.localizedDescription
        }
        isLoadingComments = false
    }

    func addComment(postId: String, content: String) async throws {
        let comment = try await api.addComment(postId: postId, content: content)
        comments[postId, default: []].append(comment)
        commentCounts[postId, default: 0] += 1
    }

    func loadCommentCounts() async {
        let ids = posts.map(\.id)
        guard !ids.isEmpty else { return }
        do {
            commentCounts = try await api.fetchCommentCounts(postIds: ids)
        } catch {
            // Non-critical, silently fail
        }
    }

    // MARK: - Sorting

    var sortedPosts: [Post] {
        switch sortMode {
        case .hot:
            return posts.sorted { $0.score > $1.score }
        case .new:
            return posts.sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
        }
    }

    // MARK: - Private

    private func restoreSession() {
        guard let token = api.loadToken(), !token.isEmpty else { return }
        guard let data = KeychainHelper.load(key: Self.userCacheKey),
              let saved = try? JSONDecoder().decode(AuthResponse.self, from: data) else { return }
        user = saved
    }

    private func authenticate(
        _ action: () async throws -> AuthResponse,
        onSuccess: @escaping () -> Void = {}
    ) async {
        isLoading = true
        error = nil
        do {
            let auth = try await action()
            user = auth
            persistUser(auth)
            onSuccess()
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

    private func saveBiometricCredentials(username: String, password: String) {
        guard let passwordData = password.data(using: .utf8) else { return }
        UserDefaults.standard.set(username, forKey: BiometricConstants.savedUsernameKey)
        KeychainHelper.save(key: username, data: passwordData)
    }

    private func loadBiometricCredentials() -> (username: String, password: String)? {
        guard let username = UserDefaults.standard.string(forKey: BiometricConstants.savedUsernameKey),
              let data = KeychainHelper.load(key: username),
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }
        return (username, password)
    }

    private func clearBiometricCredentials() {
        if let username = UserDefaults.standard.string(forKey: BiometricConstants.savedUsernameKey) {
            KeychainHelper.delete(key: username)
        }
        UserDefaults.standard.removeObject(forKey: BiometricConstants.savedUsernameKey)
    }
}
