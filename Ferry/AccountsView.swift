import SwiftUI

/// A1 Accounts (DESIGN A1): each account's health with the fix inline, drag to reorder the scope bar, tap for A2, and
/// "Add Instagram account". No sign-out: each account has Remove (A2). Presented as a sheet from the inbox's account stack. Not in v1:
/// the Privacy and Reels sections (no read-receipt opt-out yet; no auto-download).
struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var connecting = false
    @State private var detail: String?
    @State private var relogin: ReloginTarget?
    @AppStorage(AppUpdate.enabledKey) private var checksForUpdates = true
    @AppStorage(AppUpdate.latestKey) private var latestRelease = ""

    var body: some View {
        List {
            Section {
                if model.accounts.isEmpty {
                    Text("No accounts yet").foregroundStyle(.secondary)
                }
                ForEach(model.orderedAccounts) { login in
                    AccountRow(login: login, open: { detail = login.id }, logIn: { relogin = ReloginTarget(id: login.id) })
                }
                .onMove { model.moveAccounts(from: $0, to: $1) }
                Button("Add Instagram account", systemImage: "plus") { connecting = true }
                    .accessibilityIdentifier("accounts.add")
            } header: {
                Text("Instagram accounts")
            } footer: {
                Text(model.accounts.count > 1 ? "Each chat stays tied to the account it belongs to. Touch and hold an account, then drag to reorder the scope bar."
                     : "Each chat stays tied to the account it belongs to.")
            }
            Section {
                if AppUpdate.fromSource {
                    Toggle("Check for new versions", isOn: $checksForUpdates)
                }
                // App Review 5.1.1: the privacy policy inside the app, not only on the App Store page.
                Link("Privacy Policy", destination: URL(string: "https://github.com/luisten/ferry-messenger/blob/main/PRIVACY.md")!)
                    .foregroundStyle(Color.primary)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(versionLine).accessibilityIdentifier("accounts.footer")
                    if let expiryLine { Text(expiryLine) }
                }
            }
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)  // A1 mockup: one row with the confirm button
        .navigationDestination(item: $detail) { AccountDetailView(loginID: $0) }
        .refreshable { await model.refreshAccounts() }
        .task { await model.refreshAccounts() }
        .environment(\.markRing, Color(.secondarySystemGroupedBackground))
        // A new account opens its detail page, where it gets a name, color and mark (O5's editor).
        .sheet(isPresented: $connecting) { ConnectSheet(onConnected: { detail = $0 }) }
        .sheet(item: $relogin) { ReloginSheet(loginID: $0.id) }
    }

    /// "Ferry Messenger 1.0" (DESIGN A1 footer; no server any more), "Ferry Messenger 1.7-RC1" for a release candidate
    /// (`FERRY_PRERELEASE`, Config/Base.xcconfig), "(Debug)" after it in a DEBUG build.
    private static let appVersion: String = {
        let candidate = AppUpdate.prerelease.isEmpty ? "" : "-\(AppUpdate.prerelease)"
        #if DEBUG
        return "Ferry Messenger \(AppUpdate.version)\(candidate) (Debug)"
        #else
        return "Ferry Messenger \(AppUpdate.version)\(candidate)"
        #endif
    }()

    /// The version, then "· 1.8 is out" (a link to how to update) when a build from source has seen a newer release.
    private var versionLine: AttributedString {
        var latest = checksForUpdates ? latestRelease : ""
        #if DEBUG
        latest = DebugFixtures.latestRelease ?? (DebugFixtures.demo ? "" : latest)  // the screenshots show no release
        #endif
        guard AppUpdate.fromSource, AppUpdate.isNewer(latest, than: AppUpdate.version, prerelease: AppUpdate.prerelease)
        else { return AttributedString(Self.appVersion) }
        var link = AttributedString("\(latest.drop { $0 == "v" }) is out")
        link.link = AppUpdate.howToUpdate
        return AttributedString("\(Self.appVersion) · ") + link
    }

    /// "Opens until 25 Nov 2026" for a build from source with a provisioning profile, and on its last 2 days, when
    /// the hour matters, the one command that renews it.
    private var expiryLine: String? {
        var expiry = AppUpdate.expiry
        #if DEBUG
        expiry = DebugFixtures.expiry ?? expiry
        #endif
        guard AppUpdate.fromSource, let expiry else { return nil }
        guard expiry.timeIntervalSinceNow < 2 * 24 * 3600 else {
            return "Opens until \(expiry.formatted(date: .abbreviated, time: .omitted))"
        }
        return "Opens until \(expiry.formatted(date: .abbreviated, time: .shortened)) · run scripts/update-iphone.sh to renew it"
    }
}

/// One account: avatar, name, @handle and a status line with its glyph (DESIGN §7.1). "Log in" sits inline when the
/// account is signed out. Two separate buttons: one `List` row can't hold a link and a button that both work.
private struct AccountRow: View {
    @Environment(AppModel.self) private var model
    let login: BridgeAPI.Login
    let open: () -> Void
    let logIn: () -> Void

    var body: some View {
        let identity = model.identities[login.id]
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 14) {
                    AccountAvatar(identity: identity, avatarURL: login.profile?.avatar, initial: login.displayName, size: 44,
                                  showsMark: model.hasSeveralAccounts)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(identity?.name ?? login.displayName).font(.headline)
                        if let username = login.profile?.username {
                            Text("@\(username)").font(.subheadline).foregroundStyle(.inkSecondary)
                        }
                        // Which account has Instagram's two tabs.
                        if login.isProfessional {
                            Text("Professional · Primary and General").font(.footnote).foregroundStyle(.inkSecondary)
                        }
                        HealthLabel(health: login.health).font(.caption)
                    }
                    Spacer(minLength: 0)
                    if login.health != .needsLogin {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("accounts.row")
            if login.health == .needsLogin {
                Button("Log in", action: logIn).buttonStyle(.glassProminent).labelOnTint().accessibilityIdentifier("accounts.logIn")
            }
        }
        .padding(.vertical, 4)
    }
}

/// Status glyph + label (DESIGN §7.1: status always carries a glyph, never color alone).
struct HealthLabel: View {
    let health: BridgeAPI.Login.Health

    var body: some View {
        // HStacks, not Labels: inside a List a Label's icon gets the row's wide icon column.
        HStack(spacing: 5) {
            switch health {
            case .connected: Image(systemName: "checkmark.circle.fill")
            case .connecting, .syncing, .reconnecting: ProgressView().controlSize(.mini)
            case .needsLogin: Image(systemName: "exclamationmark.triangle.fill")
            case .error: Image(systemName: "exclamationmark.circle.fill")
            }
            Text(health.label)
        }
        .foregroundStyle(color)
    }

    private var color: Color {
        switch health {
        case .connected: .statusOK
        case .connecting, .syncing, .reconnecting: .inkSecondary
        case .needsLogin: .statusWarn
        case .error: .statusError
        }
    }
}

// MARK: - A2 Account detail

/// DESIGN A2: header row, the name/color/mark editor with live preview (saved as you go, whenever it's valid), status
/// with the recovery action, the E2EE note, and Remove. No notification toggles (D6).
struct AccountDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let loginID: String
    @State private var draft: AccountIdentity?
    @State private var confirmingRemove = false
    @State private var removing = false
    @State private var error: String?
    @State private var relogin: ReloginTarget?

    var body: some View {
        if let login = model.accounts.first(where: { $0.id == loginID }), let identity = model.identities[loginID] {
            form(login, identity)
        } else {
            ContentUnavailableView("Account removed", systemImage: "person.crop.circle.badge.xmark")
        }
    }

    private func form(_ login: BridgeAPI.Login, _ identity: AccountIdentity) -> some View {
        let handle = login.profile?.username.map { "@\($0)" } ?? identity.name
        let editing = Binding(get: { draft ?? identity }, set: { draft = $0 })
        return Form {
            Section {
                // A compact row like A1's, without a second copy of the name (the title has it), so the editor starts
                // on the first screen.
                HStack(spacing: 14) {
                    AccountAvatar(identity: editing.wrappedValue, avatarURL: login.profile?.avatar, initial: login.displayName, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(handle)
                        HealthLabel(health: login.health).font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            IdentityEditor(draft: editing, loginID: loginID, login: login)
            Section("Status") {
                LabeledContent("State", value: login.health.label)
                if let ts = login.state?.timestamp {
                    LabeledContent("Since", value: Date(timeIntervalSince1970: ts).formatted(.relative(presentation: .named)))
                }
                if case .error(let message?) = login.health { Text(message).font(.footnote).foregroundStyle(.inkSecondary) }
                if login.health == .needsLogin {
                    Button("Log in again") { relogin = ReloginTarget(id: loginID) }
                }
            }
            Section {
                Label("Instagram's end-to-end encrypted chats can't be shown here. Open them in Instagram.", systemImage: "lock")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
            Section {
                Button(role: .destructive) { confirmingRemove = true } label: {
                    if removing { ProgressView() } else { Text("Remove Account…") }
                }
                .disabled(removing)
                .accessibilityIdentifier("account.remove")
            }
        }
        .navigationTitle(identity.name)
        .navigationBarTitleDisplayMode(.inline)
        .listSectionSpacing(.compact)  // the editor up to Mark on the first screen, as in O5
        .contentMargins(.top, 0, for: .scrollContent)
        .environment(\.markRing, Color(.secondarySystemGroupedBackground))
        .onChange(of: draft) { _, draft in
            guard var draft, AccountIdentity.problems(draft, for: loginID, among: model.identities).isEmpty else { return }
            draft.name = draft.name.trimmingCharacters(in: .whitespaces)
            if draft != model.identities[loginID] { model.setIdentity(draft, for: loginID) }
        }
        .sheet(item: $relogin) { ReloginSheet(loginID: $0.id) }
        // DESIGN A2 copy (DESIGN §16 Q2): no logout reaches Instagram; the session and the chats leave this iPhone.
        .alert("Remove \(identity.name)?", isPresented: $confirmingRemove) {
            Button("Remove Account", role: .destructive) { Task { await remove() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Chats from \(handle) leave Ferry Messenger on this iPhone. Your Instagram account and its chats on Instagram aren't affected. To add it back, you'll log in to Instagram again.")
        }
        .alert("Couldn't remove the account", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }

    private func remove() async {
        removing = true
        defer { removing = false }
        do {
            try await model.removeAccount(loginID)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

}

// MARK: - A3 Re-login

/// DESIGN A3: why the account needs a login, that nothing is lost, then "Log in again" opens the instagram.com sheet
/// for this account. Closes itself once the account is no longer signed out.
struct ReloginSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let loginID: String
    @State private var connecting = false

    var body: some View {
        let login = model.accounts.first { $0.id == loginID }
        let identity = model.identities[loginID]
        let name = identity?.name ?? login?.displayName ?? "this account"
        let handle = login?.profile?.username.map { "@\($0)" } ?? name
        let others = model.orderedAccounts.filter { $0.id != loginID && !$0.health.needsUser }
            .map { model.identities[$0.id]?.name ?? $0.displayName }
        VStack(spacing: 14) {
            AccountAvatar(identity: identity, avatarURL: login?.profile?.avatar, initial: login?.displayName ?? name, size: 64, showsMark: false)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.orange)
                        .padding(3).background(Color(.systemBackground), in: .circle).offset(x: 8, y: 8)
                }
                .padding(.top, 8)
            Text("Log in to \(name) again").font(.title2.bold()).multilineTextAlignment(.center)
            Text("Instagram ended the session for \(handle). This usually happens after a password change, or when Instagram resets logins.")
                .font(.subheadline).foregroundStyle(.inkSecondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                Label("Your chats are safe. Missed messages sync after you log in.", systemImage: "checkmark.circle")
                if let line = Inbox.othersKeepWorking(others) { Label(line, systemImage: "checkmark.circle") }
            }
            .fixedSize(horizontal: false, vertical: true)
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            Button { connecting = true } label: { Text("Log in again").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).labelOnTint().controlSize(.large)
                .accessibilityIdentifier("relogin.logIn")
            Button("Not now") { dismiss() }.accessibilityIdentifier("relogin.notNow")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .overlay(alignment: .topTrailing) {
            // A3 mockup's close button, well away from "Log in again".
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly).font(.body.weight(.semibold)).foregroundStyle(Color.primary)
                .frame(width: 44, height: 44).glassEffect(.regular.interactive(), in: .circle)
                .padding(12)
                .accessibilityIdentifier("relogin.close")
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $connecting, onDismiss: {
            if model.accounts.first(where: { $0.id == loginID })?.health != .needsLogin { dismiss() }
        }) {
            ConnectSheet(reloginID: loginID)
        }
    }
}
