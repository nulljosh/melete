import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Build it: a picture while the model works, then the working page inside a device frame.
/// You can change the app in words, take a change back, and share it. Shared by both apps.
struct BuildSection: View {
    @Environment(AppState.self) private var appState
    let postId: String
    /// The app already on the card, if the idea has one.
    var linked: String?

    private enum Work { case opening, building, changing }

    @State var app: BuiltPage?
    @State private var versions: [String] = []
    @State private var picture: Image?
    @State private var work: Work?
    @State private var change = ""
    @State private var pdf: PDFFile?
    @State private var saving = false
    @State private var error: String?
    @State private var device = Device.iphone

    private var older: String? {
        guard let share = app?.share, let at = versions.firstIndex(of: share), at > 0 else { return nil }
        return versions[at - 1]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let picture {
                picture.resizable().scaledToFit()
                    .frame(maxWidth: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            if let app { preview(app) }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            if app == nil || work == .building {
                Button(action: startBuild) {
                    HStack(spacing: 8) {
                        if work != nil { ProgressView().controlSize(.small) }
                        Text(work == .building ? "Building, about a minute" : work == .opening ? "Opening the app" : "Build it")
                    }
                    .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(work != nil)
                .frame(maxWidth: 360)
                .frame(maxWidth: .infinity)
            }
            if !appState.isLoggedIn {
                Text("Free to browse. Building needs an account.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .task { await reopen() }
        .fileExporter(isPresented: $saving, document: pdf, contentType: .pdf, defaultFilename: pdf?.name) { result in
            if case .failure(let failure) = result { error = failure.localizedDescription }
        }
    }

    @ViewBuilder private func preview(_ app: BuiltPage) -> some View {
        Picker("Device", selection: $device) {
            ForEach(Device.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        DeviceFrame(device: device, app: app, onPDF: { pdf = $0 }, onError: { error = $0 })
            .id(app)   // a new version gets a new page, so the old one can never save into its data
        if pdf != nil {
            Button("Save the PDF") { saving = true }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
        }
        if app.share != nil {
            HStack(spacing: 8) {
                TextField("Change something, like: bigger buttons", text: $change)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { startChange() }
                Button(work == .changing ? "Changing" : "Change it") { startChange() }
                    .buttonStyle(.bordered)
                    .disabled(change.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .disabled(work != nil)
            if let older {
                Button("Undo last change") { Task { await undo(to: older) } }
                    .disabled(work != nil)
                    .frame(maxWidth: .infinity)
            }
        }
        HStack(spacing: 16) {
            if let share = app.share, let url = URL(string: "https://flint.jaybulb.com/try?k=\(share)") {
                ShareLink("Share", item: url)
            }
            Button("Start over", action: startBuild)
                .disabled(work != nil)
        }
        .frame(maxWidth: .infinity)
    }

    private func startBuild() {
        guard appState.isLoggedIn else { appState.showAuth = true; return }
        Task { await build() }
    }

    private func build() async {
        guard work == nil else { return }
        work = .building
        error = nil
        defer { work = nil }
        // The picture is a nicety: if it fails, the build carries on without it.
        async let art: Void = drawPicture()
        do {
            let made = try await call("build", ["id": postId])
            if let share = made.share { keep(versions + [share]) }
            show(made)
        } catch {
            self.error = error.localizedDescription
        }
        await art
    }

    private func startChange() {
        guard appState.isLoggedIn else { appState.showAuth = true; return }
        Task { await changeIt() }
    }

    private func changeIt() async {
        let words = change.trimmingCharacters(in: .whitespacesAndNewlines)
        guard work == nil, !words.isEmpty, let before = app, let from = before.share else { return }
        work = .changing
        error = nil
        defer { work = nil }
        do {
            let made = try await call("build", ["id": postId, "from": from, "change": String(words.prefix(500))])
            var lost = false
            if let share = made.share {
                do { try BuiltData.carry(from: before, to: share) } catch { lost = true }
                let at = versions.firstIndex(of: from)
                keep((at.map { Array(versions[...$0]) } ?? [from]) + [share])
            }
            show(made)
            change = ""
            if lost { error = "What you typed in could not be copied over. Undo last change brings it back." }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func undo(to back: String) async {
        guard work == nil else { return }
        work = .opening
        error = nil
        defer { work = nil }
        do {
            let made = try await open(back)
            if let at = versions.firstIndex(of: back) { keep(Array(versions[...at])) }
            show(made)
        } catch {
            self.error = "The older version did not open. Try again."
        }
    }

    /// The app you made last time, or the one on the card, comes back with its data.
    private func reopen() async {
        versions = UserDefaults.standard.stringArray(forKey: "builds." + postId) ?? []
        guard app == nil, work == nil, let key = versions.last ?? linkedKey else { return }
        work = .opening
        defer { work = nil }
        // Quiet when it fails: Build it is still there.
        if let made = try? await open(key) { show(made) }
    }

    private var linkedKey: String? {
        guard let linked, let at = linked.range(of: #"/try\?k=[\w-]{12}$"#, options: .regularExpression) else { return nil }
        return String(linked[at].suffix(12))
    }

    private func show(_ made: BuiltPage) {
        pdf = nil
        app = made
    }

    private func keep(_ keys: [String]) {
        versions = keys
        UserDefaults.standard.set(keys, forKey: "builds." + postId)
    }

    private func drawPicture() async {
        guard let url = try? await reply("picture", ["id": postId]).image,
              let data = Data(base64Encoded: String(url.drop { $0 != "," }.dropFirst())) else { return }
        #if os(macOS)
        if let image = NSImage(data: data) { picture = Image(nsImage: image) }
        #else
        if let image = UIImage(data: data) { picture = Image(uiImage: image) }
        #endif
    }

    private struct Reply: Decodable { var html: String?; var image: String?; var share: String?; var root: String?; var error: String? }
    private struct Failed: LocalizedError { let errorDescription: String? }

    private func call(_ type: String, _ body: [String: String]) async throws -> BuiltPage {
        let made = try await reply(type, body)
        guard let html = made.html else { throw Failed(errorDescription: "That did not work. Try again.") }
        return BuiltPage(html: html, share: made.share, root: made.root ?? made.share)
    }

    private func open(_ key: String) async throws -> BuiltPage {
        let made = try await reply("app&k=" + key, nil)
        guard let html = made.html else { throw Failed(errorDescription: "The app did not open. Try again.") }
        return BuiltPage(html: html, share: key, root: made.root ?? key)
    }

    private func reply(_ type: String, _ body: [String: String]?) async throws -> Reply {
        var request = URLRequest(url: URL(string: "https://flint.jaybulb.com/api/ai?type=\(type)")!, timeoutInterval: 150)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(SparkAPI.shared.loadToken() ?? "")", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            NotificationCenter.default.post(name: SparkAPI.unauthorizedNotification, object: nil)
        }
        let reply = try? JSONDecoder().decode(Reply.self, from: data)
        guard status == 200, let reply else { throw Failed(errorDescription: reply?.error ?? "That did not work. Try again.") }
        return reply
    }
}

/// One version of a built app. `share` names this version, `root` the app it came from.
struct BuiltPage: Hashable {
    let html: String
    var share: String?
    var root: String?
}

/// What built apps saved, on this device. Kept per version and per app, like built-app.js on the web: a new version
/// starts from the app's latest data, and one that garbles it cannot touch the older version's copy, so Undo works.
enum BuiltData {
    static let limit = 60 * 1024 * 1024

    private static func file(_ kind: String, _ key: String?) -> URL? {
        // The key becomes a file name, so it has to look like one of ours.
        guard let key, key.wholeMatch(of: /[A-Za-z0-9_-]{12}/) != nil else { return nil }
        return URL.applicationSupportDirectory.appending(path: "BuiltApps/\(kind)-\(key).json")
    }

    static func read(_ app: BuiltPage) -> String? {
        for url in [file("version", app.share), file("app", app.root)] {
            if let url, let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        return nil
    }

    static func write(_ json: String, _ app: BuiltPage) throws {
        guard let version = file("version", app.share), let root = file("app", app.root) else { return }
        guard json.utf8.count <= limit else { throw CocoaError(.fileWriteOutOfSpace) }
        try put(json, version)
        try put(json, root)
    }

    static func carry(from before: BuiltPage, to share: String) throws {
        guard let json = read(before), let next = file("version", share) else { return }
        try put(json, next)
    }

    private static func put(_ json: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url, options: .atomic)
    }
}

struct PDFFile: FileDocument {
    static let readableContentTypes = [UTType.pdf]
    let data: Data
    let name: String

    /// Only a real PDF counts, since a stranger's words wrote the app.
    init?(base64: String, name: String) {
        guard base64.utf8.count < BuiltData.limit, let data = Data(base64Encoded: base64), data.starts(with: Data("%PDF-".utf8)) else { return nil }
        self.data = data
        let safe = name.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(60)
        self.name = safe.isEmpty ? "report" : String(safe)
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        name = "report"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

enum Device: String, CaseIterable, Identifiable {
    case iphone = "iPhone", ipad = "iPad", mac = "Mac"
    var id: String { rawValue }
    /// Screen width in points, so the page lays out as it would on the device.
    var points: CGFloat { switch self { case .iphone: 390; case .ipad: 768; case .mac: 1100 } }
    var aspect: CGFloat { switch self { case .iphone: 9 / 19.5; case .ipad: 3 / 4; case .mac: 16 / 10 } }
    var width: CGFloat { switch self { case .iphone: 260; case .ipad: 360; case .mac: 560 } }
    var radius: CGFloat { switch self { case .iphone: 40; case .ipad: 24; case .mac: 10 } }
}

private struct DeviceFrame: View {
    let device: Device
    let app: BuiltPage
    var onPDF: (PDFFile) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            if device == .mac {
                HStack(spacing: 8) {
                    ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 10, height: 10) }
                    Spacer()
                }
                .padding(8)
                .accessibilityHidden(true)
            }
            GeometryReader { space in
                HTMLView(app: app, zoom: space.size.width / device.points, onPDF: onPDF, onError: onError)
            }
            .aspectRatio(device.aspect, contentMode: .fit)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: device == .mac ? 0 : device.radius - 8))
        }
        .padding(device == .mac ? 0 : 8)
        .background(Color(white: device == .mac ? 0.2 : 0.05), in: RoundedRectangle(cornerRadius: device.radius))
        .clipShape(RoundedRectangle(cornerRadius: device.radius))
        .frame(maxWidth: device.width)
        .frame(maxWidth: .infinity)
    }
}

/// The page is model output made from text strangers wrote. It gets no network and no way to leave. It can ask for
/// three things and nothing else: keep its data, get it back, save a PDF (api/_lib/kit.js is its side of this).
struct HTMLView {
    let app: BuiltPage
    let zoom: CGFloat
    let onPDF: (PDFFile) -> Void
    let onError: (String) -> Void

    @MainActor final class Host: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
        let app: BuiltPage
        let onPDF: (PDFFile) -> Void
        let onError: (String) -> Void

        init(_ view: HTMLView) {
            app = view.app
            onPDF = view.onPDF
            onError = view.onError
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.request.url?.scheme == "about" ? .allow : .cancel
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: String] else { return replyHandler(nil, "bad message") }
            switch body["type"] {
            case "kept":
                replyHandler(BuiltData.read(app) ?? NSNull(), nil)
            case "keep":
                do {
                    try BuiltData.write(body["json"] ?? "null", app)
                    replyHandler(true, nil)
                } catch {
                    onError("This app ran out of room, so the last change was not saved.")
                    replyHandler(nil, "not saved")
                }
            case "pdf":
                guard let pdf = PDFFile(base64: body["base64"] ?? "", name: body["name"] ?? "") else { return replyHandler(nil, "bad PDF") }
                onPDF(pdf)
                replyHandler(true, nil)
            default:
                replyHandler(nil, "unknown message")
            }
        }

        #if os(macOS)
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.allowedContentTypes = [.image]
            return await panel.begin() == .OK ? panel.urls : nil
        }
        #endif
    }

    @MainActor func makeCoordinator() -> Host { Host(self) }

    @MainActor static func web(_ app: BuiltPage, _ host: Host) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(host, contentWorld: .page, name: "flint")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = host
        view.uiDelegate = host
        // The server sends the same rule with every app. This one holds even if it ever forgets.
        let policy = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'; " +
            "style-src 'unsafe-inline'; img-src data: blob:; form-action 'none'\">"
        var page = app.html
        let doctype = page.range(of: "^\\s*<!doctype[^>]*>", options: [.regularExpression, .caseInsensitive])
        page.insert(contentsOf: policy, at: doctype?.upperBound ?? page.startIndex)
        view.loadHTMLString(page, baseURL: nil)
        return view
    }

    @MainActor private func update(_ view: WKWebView) {
        if zoom > 0 { view.pageZoom = zoom }
    }
}

#if os(macOS)
extension HTMLView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { Self.web(app, context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) { update(view) }
}
#else
extension HTMLView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { Self.web(app, context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) { update(view) }
}
#endif

#Preview {
    ScrollView {
        BuildSection(postId: "preview", app: BuiltPage(html: "<!doctype html><body style='font:17px -apple-system;padding:24px'><h1>Pizza Math</h1><p>12 people: order 5 pizzas.</p></body>",
                                                       share: "preview00000", root: "preview00000"))
            .padding(24)
    }
    .frame(width: 420, height: 760)
    .environment(AppState())
}
