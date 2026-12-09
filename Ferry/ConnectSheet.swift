import SwiftUI
import WebKit

/// O3: the user logs in on instagram.com in a throwaway web view; the session cookies go to `core/` and the Keychain
/// (D7, decision C3). The app never sees the password.
struct ConnectSheet: View {
    /// Set to re-login an existing account (A3); nil adds a new one.
    var reloginID: String? = nil
    /// Called with the account ID once it's logged in (onboarding goes on to O4 with it).
    var onConnected: ((String) -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = 0
    @State private var page: LoginPage?
    @State private var store: WKWebsiteDataStore?
    @State private var gate = CookieGate.Result.waiting(missing: [])
    @State private var submitting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                            .disabled(submitting)  // cancelling mid-submit would abort a login IG already accepted
                            .accessibilityIdentifier("connect.cancel")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Reload", systemImage: "arrow.clockwise") { page?.view.reload() }
                            .disabled(page == nil || submitting)
                    }
                }
                .safeAreaInset(edge: .bottom) { if error == nil { footer } }
        }
        .interactiveDismissDisabled(submitting)
        // DESIGN O3: success when the login cookies appear, error when Instagram refuses them.
        .sensoryFeedback(.success, trigger: gate.values != nil) { _, captured in captured }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
        .task(id: attempt) { start() }
    }

    @ViewBuilder private var content: some View {
        if let error {
            ContentUnavailableView {
                Label("Couldn't connect", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try again") { self.error = nil; attempt += 1 }
                    .buttonStyle(.borderedProminent).labelOnTint()
            }
        } else if let page {
            LoginWebView(page: page)
                .id(ObjectIdentifier(page))  // "Try again" makes a new page: a new view for it, not the old one kept
                .accessibilityIdentifier("connect.web")
                .overlay(alignment: .top) {
                    if page.isLoading { ProgressView(value: page.estimatedProgress) }
                }
                .overlay {
                    if submitting {
                        ZStack {
                            Color.black.opacity(0.25).ignoresSafeArea()
                            ProgressView("Connecting…").padding(24).background(.regularMaterial, in: .rect(cornerRadius: 20))
                        }
                    }
                }
                .onChange(of: page.url) { Task { await evaluate() } }
                .onChange(of: page.isLoading) { Task { await evaluate() } }
        } else {
            ProgressView()
        }
    }

    /// Re-login names the account: finishing as a different one is refused (`AppModel.connect`).
    private var title: String {
        guard let reloginID, let handle = model.accounts.first(where: { $0.id == reloginID })?.profile?.username else {
            return "Log in to Instagram"
        }
        return "Log in as @\(handle)"
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if gate.values != nil {
                // IG's "Save your login info?" page doesn't match the logged-in URL pattern; don't leave the user stuck.
                Button { Task { await submit() } } label: {
                    Text("Logged in. Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).labelOnTint()
                .disabled(submitting)
                .accessibilityIdentifier("connect.continue")
            } else {
                Label("This is Instagram's own login page. Ferry Messenger never sees or stores your username or password, only the session Instagram gives it, kept on this iPhone in the Keychain.",
                      systemImage: "lock.shield")
                Text("Instagram may ask you to confirm it's you. Keep your Instagram app or email nearby.")
                    .foregroundStyle(.inkSecondary)
            }
        }
        .font(.footnote)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private func start() {
        page = nil; store = nil; gate = .waiting(missing: [])
        // Fresh memory-only store per attempt: nothing reaches disk and accounts never share a session.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Not a spoof: the "Mobile/15E148" suffix a stock WKWebView sends on iPhone, set anyway (SwiftUI's WebPage
        // left it out): without it instagram.com shows its "tablet app" interstitial instead of the login form.
        configuration.applicationNameForUserAgent = "Mobile/15E148"
        let page = LoginPage(configuration: configuration)
        page.view.load(URLRequest(url: CookieStep.instagram.url))
        store = page.view.configuration.websiteDataStore
        self.page = page
    }

    private func evaluate() async {
        guard let store, let page, !submitting else { return }
        gate = CookieGate.evaluate(.instagram, cookies: await store.httpCookieStore.allCookies(), url: page.url)
        if gate.isReady { await submit() }
    }

    /// Instagram's index, mailbox and socket for the new session (`IGLogin`), then the Keychain. The cookies live in
    /// this view's state only until then.
    private func submit() async {
        guard !submitting, let values = gate.values else { return }
        submitting = true
        defer { submitting = false }
        do {
            let id = try await model.connect(cookies: values, reloginID: reloginID)
            onConnected?(id)
            dismiss()
        } catch {
            self.error = (error as? IGCore.Failure).flatMap { InstagramLogin.message(reason: $0.reason) } ?? error.localizedDescription
        }
    }
}

/// The login's web view, a stock `WKWebView` (SwiftUI's `WebView` and `WebPage` need iOS 26), with what the sheet
/// watches (its address, whether it's loading, how far) observed for SwiftUI. Instagram's login is a single-page app:
/// its address changes without a navigation, which KVO on `url` sees.
@Observable private final class LoginPage: NSObject, WKNavigationDelegate {
    nonisolated deinit {}  // not isolated: iOS 18 can abort in an isolated one (CLAUDE.md, "isolated deinit")
    let view: WKWebView
    private(set) var url: URL?
    private(set) var isLoading = false
    private(set) var estimatedProgress = 0.0
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(configuration: WKWebViewConfiguration) {
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        view.navigationDelegate = self
        // WebKit sends these on the main thread.
        observations = [
            view.observe(\.url) { [weak self] view, _ in MainActor.assumeIsolated { self?.url = view.url } },
            view.observe(\.isLoading) { [weak self] view, _ in MainActor.assumeIsolated { self?.isLoading = view.isLoading } },
            view.observe(\.estimatedProgress) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.estimatedProgress = view.estimatedProgress }
            },
        ]
    }

    /// Logging out in this web view would kill the session the app just received.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if let url = action.request.url, InstagramLogin.isLogoutURL(url) { return .cancel }
        return .allow
    }
}

private struct LoginWebView: UIViewRepresentable {
    let page: LoginPage
    func makeUIView(context: Context) -> WKWebView { page.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
