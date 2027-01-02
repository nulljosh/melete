import AuthenticationServices
import LocalAuthentication
import SwiftUI
import UIKit

// MARK: - Root

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedTab = Int(ProcessInfo.processInfo.environment["UITEST_TAB"] ?? "") ?? 0

    var body: some View {
        @Bindable var appState = appState
        TabView(selection: $selectedTab) {
            FeedView()
                .tabItem { Label("Feed", systemImage: selectedTab == 0 ? "flame.fill" : "flame") }
                .tag(0)
            CreateView(selectedTab: $selectedTab)
                .tabItem { Label("Create", systemImage: selectedTab == 1 ? "plus.circle.fill" : "plus.circle") }
                .tag(1)
            ProfileView()
                .tabItem { Label("Profile", systemImage: selectedTab == 2 ? "person.circle.fill" : "person.circle") }
                .tag(2)
        }
        .tint(.sparkBlue)
        .onChange(of: selectedTab) { _, _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .sheet(isPresented: $appState.showAuth) {
            AuthSheet()
        }
        .overlay(alignment: .top) {
            if appState.errorBanner != nil {
                ErrorBanner()
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 4)
            }
        }
        .animation(.spring(duration: 0.3), value: appState.errorBanner != nil)
    }
}

// MARK: - Error Banner

struct ErrorBanner: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if let msg = appState.errorBanner {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.white)
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Spacer()
                Button {
                    appState.dismissError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16)
            .padding(.vertical, 4)
            .background(Color(hex: "c62828"), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }
}

// MARK: - Feed

struct FeedView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState
        NavigationStack {
            Group {
                if appState.isFeedLoading && appState.posts.isEmpty {
                    FireflyLoader(label: "Loading ideas...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if appState.posts.isEmpty {
                    ContentUnavailableView("No ideas yet", systemImage: "sparkles", description: Text("Be the first to share an idea."))
                } else {
                    List {
                        Picker("Sort", selection: $state.sortMode) {
                            ForEach(AppState.SortMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .sensoryFeedback(.selection, trigger: appState.sortMode)

                        ForEach(Array(appState.sortedPosts.enumerated()), id: \.element.id) { place, post in
                            // ponytail: hidden link drops the row chevron so cards run full width (iOS 17 has no indicator modifier)
                            ZStack {
                                NavigationLink(value: post) { EmptyView() }.opacity(0)
                                PostCard(post: post, rank: appState.sortMode == .hot ? place + 1 : nil)
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable { await appState.loadPosts() }
                }
            }
            .background(Color.paper)
            .navigationTitle("Flint")
            .navigationDestination(for: Post.self) { post in
                PostDetailView(post: post)
            }
            .task { await appState.loadPosts() }
        }
    }
}

struct PostCard: View {
    @Environment(AppState.self) private var appState
    let post: Post
    var rank: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(rank.map { "\($0). \(post.title)" } ?? post.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            Text(post.content ?? "")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            HStack(spacing: 4) {
                VoteButton(label: "up", icon: "arrow.up", postId: post.id)
                Text("\(post.score)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText(value: Double(post.score)))
                    .animation(.spring(duration: 0.3), value: post.score)
                VoteButton(label: "down", icon: "arrow.down", postId: post.id)

                Spacer()

                if let count = appState.commentCounts[post.id], count > 0 {
                    Label("\(count)", systemImage: "bubble.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(count) comment\(count == 1 ? "" : "s")")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.hairline))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(post.title), \(post.score) votes")
    }
}

struct VoteButton: View {
    @Environment(AppState.self) private var appState
    let label: String
    let icon: String
    let postId: String

    private var isVoting: Bool {
        appState.votingPostIds.contains(postId)
    }

    // Lit when this is the way you voted.
    private var isMine: Bool {
        let mine = appState.posts.first(where: { $0.id == postId })?.myVote ?? 0
        return mine == (label == "up" ? 1 : -1)
    }

    var body: some View {
        Button {
            guard appState.isLoggedIn else { appState.showAuth = true; return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await appState.vote(postId: postId, type: label) }
        } label: {
            // No spinner: the vote shows at once and the server agrees or it reverts.
            Image(systemName: isMine ? "\(icon).circle.fill" : icon)
                .font(isMine ? .body : .subheadline)
                .symbolRenderingMode(.palette)
                .foregroundStyle(isMine ? Color.onAccent : appState.isLoggedIn ? Color.sparkBlue : Color.secondary, Color.bulb)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isVoting)
        .accessibilityLabel("Vote \(label)")
        .accessibilityAddTraits(isMine ? .isSelected : [])
    }
}

// MARK: - Create

struct CreateView: View {
    @Environment(AppState.self) private var appState
    @Binding var selectedTab: Int

    @State private var title = ""
    @State private var content = ""
    @State private var isPosting = false
    @State private var errorMsg: String?
    @State private var brainstorm = false

    var body: some View {
        NavigationStack {
            Group {
            if brainstorm {
                IdeaBaseView()
            } else {
            Form {
                Section("Idea") {
                    TextField("Title", text: $title)
                    TextField("Description", text: $content, axis: .vertical)
                        .lineLimit(4...8)
                    HStack {
                        Spacer()
                        Text("\(content.count)/500")
                            .font(.caption)
                            .foregroundStyle(content.count > 500 ? .red : .secondary)
                    }
                }
                if let err = errorMsg {
                    Section {
                        Text(err)
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
                Section {
                    Button(action: post) {
                        if isPosting {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Text("Post")
                                .frame(maxWidth: .infinity)
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canPost)
                } footer: {
                    Text("Your idea is posted under Apache 2.0, so anyone can build it.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.paper)
            }
            }
            .safeAreaInset(edge: .top) {
                Picker("Mode", selection: $brainstorm) {
                    Text("Write").tag(false)
                    Text("Brainstorm").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.paper)
            }
            .navigationTitle("Create")
            .overlay {
                if !appState.isLoggedIn {
                    ContentUnavailableView {
                        Label("Sign in to post", systemImage: "lock")
                    } description: {
                        Text("Create an account or log in to share ideas.")
                    } actions: {
                        Button("Sign In") { appState.showAuth = true }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.paper)
                }
            }
        }
    }

    private var canPost: Bool {
        appState.isLoggedIn && !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !content.trimmingCharacters(in: .whitespaces).isEmpty && content.count <= 500 && !isPosting
    }

    private func post() {
        isPosting = true
        errorMsg = nil
        Task {
            do {
                try await appState.createPost(
                    title: title,
                    content: content,
                    category: "General"
                )
                if let post = appState.posts.first {
                    try? await appState.requestEnrichment(postId: post.id)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                title = ""
                content = ""
                selectedTab = 0
            } catch {
                errorMsg = error.localizedDescription
            }
            isPosting = false
        }
    }
}

// MARK: - Profile

struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmingDeleteAccount = false
    @State private var serverPosts: [Post]?

    // The feed only holds one page, so your own ideas come from /api/user.
    var myPosts: [Post] {
        guard let username = appState.user?.username else { return [] }
        return serverPosts ?? appState.posts.filter { $0.author?.username == username }
    }

    var body: some View {
        NavigationStack {
            List {
                if appState.isLoggedIn, let user = appState.user {
                    Section {
                        HStack(spacing: 14) {
                            Circle()
                                .fill(Color.bulb)
                                .frame(width: 60, height: 60)
                                .overlay(
                                    Text(String(user.username.prefix(1)).uppercased())
                                        .font(.title2.bold())
                                        .foregroundStyle(Color.onAccent)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.username)
                                    .font(.headline)
                                Text("\(myPosts.count) post\(myPosts.count == 1 ? "" : "s")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if !myPosts.isEmpty {
                        Section("Your Ideas") {
                            ForEach(myPosts) { post in
                                NavigationLink(destination: PostDetailView(post: post)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(post.title)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(2)
                                    HStack {
                                        Spacer()
                                        Label("\(post.score)", systemImage: "arrow.up")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                                }
                            }
                            .onDelete { offsets in
                                let toDelete = offsets.map { myPosts[$0] }
                                for post in toDelete {
                                    Task {
                                        do {
                                            try await appState.deletePost(id: post.id)
                                            serverPosts?.removeAll { $0.id == post.id }
                                        } catch {
                                            appState.errorBanner = error.localizedDescription
                                        }
                                    }
                                }
                            }
                        }
                    }

                    FlintProSection(appState: appState)

                    Section {
                        Button(role: .destructive) {
                            appState.logout()
                        } label: {
                            Label("Sign Out", systemImage: "arrow.right.square")
                        }
                    }

                    Section {
                        Button(role: .destructive) {
                            confirmingDeleteAccount = true
                        } label: {
                            Label("Delete Account", systemImage: "trash")
                        }
                    } footer: {
                        Text("Permanently deletes your account. This cannot be undone.")
                    }
                } else {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "person.circle")
                                .font(.largeTitle)
                                .imageScale(.large)
                                .accessibilityHidden(true)
                                .foregroundStyle(.secondary)
                            Text("Not signed in")
                                .font(.headline)
                            Button("Sign In / Register") {
                                appState.showAuth = true
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .tint(.sparkBlue)
                            .accessibilityIdentifier("signin_button")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                    .listRowBackground(Color.clear)
                }

                SettingsSection()
            }
            .scrollContentBackground(.hidden)
            .background(Color.paper)
            .navigationTitle("Profile")
            .task(id: "\(appState.user?.username ?? "")-\(appState.posts.count)") {
                guard let username = appState.user?.username else { serverPosts = nil; return }
                if let profile = try? await appState.api.fetchUserProfile(username: username) {
                    serverPosts = profile.posts
                }
            }
            .confirmationDialog(
                "Delete your account?",
                isPresented: $confirmingDeleteAccount,
                titleVisibility: .visible
            ) {
                Button("Delete Account", role: .destructive) {
                    Task { _ = await appState.deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your account. This cannot be undone.")
            }
        }
    }
}

// MARK: - Auth Sheet

struct AuthSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var biometryType: LABiometryType = .none

    private var canUseBiometrics: Bool {
        biometryType != .none
    }

    private var biometricLabel: String {
        biometryType == .faceID ? "Face ID" : "Touch ID"
    }

    private var biometricIcon: String {
        biometryType == .faceID ? "faceid" : "touchid"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Picker("Mode", selection: $tab) {
                    Text("Sign In").tag(0)
                    Text("Register").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if tab == 0, canUseBiometrics, appState.hasSavedBiometricCredentials() {
                    Button {
                        Task {
                            await appState.biometricLogin()
                        }
                    } label: {
                        Label("Sign in with \(biometricLabel)", systemImage: biometricIcon)
                            .frame(maxWidth: .infinity)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.bordered)
                    .tint(.sparkBlue)
                    .padding(.horizontal)
                }

                VStack(spacing: 12) {
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.email, .fullName]
                    } onCompletion: { result in
                        Task { await appState.handleAppleSignIn(result: result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .padding(.horizontal)
                }

                HStack {
                    Rectangle().frame(height: 1).foregroundStyle(.quaternary)
                    Text("or").font(.caption).foregroundStyle(.secondary)
                    Rectangle().frame(height: 1).foregroundStyle(.quaternary)
                }
                .padding(.horizontal, 32)

                VStack(spacing: 14) {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal)

                    if tab == 1 {
                        TextField("Email (optional)", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                            .padding(.horizontal)
                    }

                    SecureField("Password", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal)
                }

                if let err = appState.error {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                Button(action: submit) {
                    if appState.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(tab == 0 ? "Sign In" : "Create Account")
                            .frame(maxWidth: .infinity)
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .tint(.sparkBlue)
                .controlSize(.large)
                .disabled(!canSubmit)
                .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 24)
            .onAppear {
                tab = appState.authStartsOnRegister ? 1 : 0
                appState.authStartsOnRegister = false
            }
            .navigationTitle(tab == 0 ? "Sign In" : "Register")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        appState.error = nil
                        dismiss()
                    }
                }
            }
            .onAppear {
                biometryType = appState.biometricBiometryType()
            }
        }
    }

    private var canSubmit: Bool {
        !username.isEmpty && !password.isEmpty && !appState.isLoading
    }

    private func submit() {
        Task {
            if tab == 0 {
                await appState.login(username: username, password: password)
            } else {
                await appState.register(username: username, email: email.isEmpty ? nil : email, password: password)
            }
        }
    }
}

// MARK: - Auth Toolbar Button

// MARK: - Date Formatting

enum DateFormatting {
    nonisolated(unsafe) static let isoFormatter: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt
    }()

    nonisolated(unsafe) static let isoFormatterNoFraction: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt
    }()

    nonisolated(unsafe) static let relativeFormatter: RelativeDateTimeFormatter = {
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .abbreviated
        return fmt
    }()

    static func relativeDate(_ iso: String) -> String {
        guard let date = isoFormatter.date(from: iso)
                ?? isoFormatterNoFraction.date(from: iso) else { return "" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Settings

struct SettingsSection: View {
    @Environment(AppState.self) private var appState
    @AppStorage("daily_idea") private var dailyIdea = true

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Section {
            Toggle(isOn: $dailyIdea) {
                Label("Today's idea at 9", systemImage: "bell")
            }
            .tint(.sparkBlue)
            .onChange(of: dailyIdea) { _, on in
                Task { on ? await DailyIdea.schedule() : DailyIdea.cancel() }
            }
            Link(destination: URL(string: "https://flint.jaybulb.com/support.html")!) {
                Label("Support", systemImage: "questionmark.circle")
            }
            Link(destination: URL(string: "https://flint.jaybulb.com/tos.html")!) {
                Label("Terms and Privacy", systemImage: "doc.text")
            }
        } header: {
            Text("Settings")
        } footer: {
            Text("Flint \(version)")
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
    }
}

// MARK: - Icons and motion

// The primary action everywhere: flat yellow, black label.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color.bulb.opacity(isEnabled ? 1 : 0.4), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

// A spark that breathes while the feed loads.
struct FireflyLoader: View {
    let label: String
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 18) {
            PhaseAnimator(still ? [true] : [false, true]) { lit in
                Circle()
                    .fill(Color.bulb)
                    .frame(width: 22, height: 22)
                    .shadow(color: Color.bulb.opacity(lit ? 0.9 : 0.2), radius: lit ? 22 : 6)
                    .scaleEffect(lit ? 1.15 : 0.85)
                    .offset(y: lit ? -6 : 6)
            } animation: { _ in .easeInOut(duration: 1.1) }
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Color Extension

extension Color {
    // Apple's own colours, so the app follows the system. The web copies them in brand/tokens.css.
    // ponytail: sparkBlue and bulb keep their old names. One tints text, the other fills buttons.
    static let sparkBlue = Color.blue
    static let paper = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let hairline = Color(uiColor: .separator)
    static let paper2 = Color(uiColor: .tertiarySystemFill)
    static let bulb = Color.blue
    static let onAccent = Color.white
    static let bulbDeep = sparkBlue

    init(light: String, dark: String) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }

    init(hex: String) {
        let scanner = Scanner(string: hex)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

#Preview {
    ContentView()
        .environment(AppState())
}
