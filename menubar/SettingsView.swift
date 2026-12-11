// SettingsView.swift — la fenêtre principale de Mugshot.
//
// C'est ce que voit l'utilisateur quand il ouvre l'app. Elle commence par répondre à la
// question « est-ce que ça marche ? » et donne accès aux réglages de chaque fonction.
import SwiftUI
import Carbon.HIToolbox

struct SettingsView: View {
    static let size = CGSize(width: 460, height: 486)

    @ObservedObject var settings = Settings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var setup = SetupFlow()
    @StateObject private var lockSetup = LockScreenSetupFlow()
    var onEnroll: (_ appending: Bool) -> Void
    var onApply: () -> Void          // redémarre le daemon avec le nouvel env

    @State private var sudoActive = Status.sudoActive
    @State private var enrolled = Status.enrolled
    @State private var busy = false
    @State private var note = ""
    @State private var showingSetup = false
    @State private var showingLockSetup = false
    @State private var testResult: TestResult?
    @State private var isTesting = false
    @State private var accessibilityTrusted = LockScreenAccessibility.isTrusted
    @State private var hasPassword = false
    @State private var page: Page?
    // Listé une fois : brancher un iPhone pendant que la fenêtre est ouverte est rare,
    // et ré-interroger AVFoundation à chaque rendu réveillerait le téléphone.
    @State private var cameras = Cameras.list()
    @State private var fusionDisplays = FusionDisplay.available()

    struct TestResult { let ok: Bool; let detail: String }

    private enum Page: Hashable {
        case face, session, preferences

        static let homePages: [Self] = [.face, .session]

        var title: String {
            switch self {
            case .face: return L("home.face")
            case .session: return L("home.session")
            case .preferences: return L("set.title")
            }
        }

        var glyph: MugshotGlyph {
            switch self {
            case .face: return .face
            case .session: return .session
            case .preferences: return .preferences
            }
        }
    }

    var body: some View {
        ZStack {
            if let page {
                detailPage(page)
                    .transition(pageTransition(.trailing))
                    .id(page)
            } else {
                home
                    .transition(pageTransition(.leading))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .background(Brand.surface.ignoresSafeArea())
        .tint(Brand.statusGreen)
        .onExitCommand { if page != nil { navigate(to: nil) } }
        .onAppear {
            refreshStatus()
            resumeLockSetup()
            fusionDisplays = FusionDisplay.available()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            accessibilityTrusted = LockScreenAccessibility.isTrusted
        }
        .onReceive(NotificationCenter.default.publisher(for: .mugshotContinueSetup)) { _ in
            refreshStatus()
            resumeLockSetup()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // L'autorisation Accessibilité change hors de l'app. Au retour de
            // Réglages Système, l'interface doit refléter la nouvelle valeur sans
            // demander de fermer puis rouvrir la fenêtre.
            refreshStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            fusionDisplays = FusionDisplay.available()
        }
        .sheet(isPresented: $showingSetup) {
            SetupSheet(flow: setup) {
                showingSetup = false
                refreshStatus()
            }
        }
        .sheet(isPresented: $showingLockSetup) {
            LockScreenSetupSheet(flow: lockSetup) {
                showingLockSetup = false
                refreshStatus()
            }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(spacing: 0) {
                statusHero
                    .padding(.top, 27)
                    .padding(.bottom, 23)
                VStack(spacing: 0) {
                    Divider()
                    ForEach(Page.homePages, id: \.self) { destination in
                        let status = homeStatus(for: destination)
                        Button { navigate(to: destination) } label: {
                            Label {
                                HStack(spacing: 9) {
                                    Text(destination.title)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Text(status.title)
                                        .foregroundStyle(status.color)
                                        .multilineTextAlignment(.trailing)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .contentTransition(.opacity)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                            } icon: {
                                MugshotIcon(glyph: destination.glyph, size: 19)
                            }
                            .font(.system(size: 13))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 8)
                            .frame(minHeight: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(MugshotRowButton())
                        .accessibilityLabel(destination.title)
                        .accessibilityValue(status.title)
                        Divider()
                    }
                    terminalRow
                    Divider()
                }
                HStack {
                    if !note.isEmpty {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button { navigate(to: .preferences) } label: {
                        MugshotIcon(glyph: .preferences, size: 17)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.large)
                    .accessibilityLabel(L("set.title"))
                    .help(L("set.title"))
                    .keyboardShortcut(",", modifiers: .command)
                }
                .padding(.top, 8)
                .padding(.trailing, 4)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 12)
        }
    }

    private var terminalRow: some View {
        HStack(spacing: 9) {
            Label {
                Text(L("menu.capability.terminal"))
            } icon: {
                MugshotIcon(glyph: .terminal, size: 19)
            }
            Spacer(minLength: 8)
            if busy {
                ProgressView().controlSize(.small)
                    .accessibilityLabel(L("menu.capability.terminal"))
            } else if sudoActive {
                Menu {
                    Button(L("set.sudo.disable"), role: .destructive, action: disableSudo)
                } label: {
                    Text(L("home.terminal.on"))
                }
                .menuStyle(.borderlessButton)
                .foregroundStyle(Brand.statusGreen)
                .fixedSize()
                .accessibilityLabel(L("set.section.sudo"))
                .accessibilityValue(L("home.terminal.on"))
                .help(L("set.sudo.desc"))
            } else {
                Button(L("banner.nosudo.action"), action: beginSetup)
                    .buttonStyle(.borderless)
                    .tint(Brand.statusGreen)
                    .help(L("set.sudo.desc"))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }

    private var statusHero: some View {
        VStack(spacing: 13) {
            MugshotWelcomeMark(testing: isTesting, result: testResult?.ok)
            VStack(spacing: 6) {
                Text(bannerTitle)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if showsBannerDetail {
                    Text(bannerDetail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .contentTransition(.opacity)
            HStack {
                if isTesting {
                    ProgressView().controlSize(.small)
                        .frame(height: 36)
                        .accessibilityLabel(bannerTitle)
                } else {
                    let (label, action) = bannerAction
                    Button(label, action: action)
                        .buttonStyle(MugshotPrimaryButton())
                        .disabled(busy)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isTesting)
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: bannerTitle)
    }

    private func homeStatus(for destination: Page) -> (title: String, color: Color) {
        switch destination {
        case .face:
            return enrolled ? (L("home.enrolled"), Brand.statusGreen)
                            : (L("menu.capability.setup"), .secondary)
        case .session:
            if lockReady { return (L("home.session.on"), Brand.statusGreen) }
            if lockConfigured { return (L("set.lockscreen.permission"), .secondary) }
            return (L("menu.capability.setup"), .secondary)
        case .preferences:
            return ("", .secondary)
        }
    }

    private func detailPage(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { navigate(to: nil) } label: {
                    Label(L("home.back"), systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(.horizontal, 25)
            .padding(.vertical, 15)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 10) {
                        MugshotIcon(glyph: page.glyph, size: 21)
                            .foregroundStyle(Brand.statusGreen)
                        Text(page.title)
                            .font(.system(size: 22, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    Divider()
                    switch page {
                    case .face: faceSection
                    case .session: lockScreenSection
                    case .preferences: behaviourSection
                    }
                    if !note.isEmpty {
                        Text(note).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(25)
            }
            if page == .preferences {
                Divider()
                footer
            }
        }
    }

    private func navigate(to destination: Page?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
            page = destination
        }
    }

    private func pageTransition(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .identity : .offset(x: edge == .leading ? -24 : 24).combined(with: .opacity)
    }

    private var lockConfigured: Bool {
        settings.screenUnlockEnabled && hasPassword
    }
    private var lockReady: Bool { enrolled && lockConfigured && accessibilityTrusted }
    private var showsBannerDetail: Bool {
        isTesting || testResult != nil || !enrolled || (lockConfigured && !accessibilityTrusted)
            || (!sudoActive && !lockReady)
    }
    private var bannerTitle: String {
        if isTesting { return L("banner.testing.title") }
        if let result = testResult {
            return result.ok ? L("notify.test.ok") : L("notify.test.fail")
        }
        if !enrolled { return L("banner.noface.title") }
        if lockConfigured && !accessibilityTrusted { return L("set.lockscreen.permission") }
        if !sudoActive && !lockReady { return L("banner.nosudo.title") }
        return L("banner.ready.title")
    }
    private var bannerDetail: String {
        if isTesting { return L("banner.testing.detail") }
        if let result = testResult {
            return result.ok ? L("banner.test.ok.detail") : L("banner.test.fail.detail")
        }
        if !enrolled { return L("banner.noface.detail") }
        if lockConfigured && !accessibilityTrusted {
            return L("banner.accessibility.detail")
        }
        if !sudoActive { return L("banner.nosudo.detail") }
        return L("banner.ready.detail")
    }
    private var bannerAction: (String, () -> Void) {
        if !enrolled { return (L("set.face.setup"), { onEnroll(false) }) }
        if lockConfigured && !accessibilityTrusted {
            return (L("set.lockscreen.accessibility.short"), openAccessibilitySettings)
        }
        if !sudoActive && !lockReady { return (L("banner.nosudo.action"), beginSetup) }
        return (L("banner.ready.action"), runTest)
    }

    // ---- section visage ----
    private var faceSection: some View {
        panel {
            HStack {
                Label(enrolled ? L("set.face.yes") : L("set.face.no"),
                      systemImage: enrolled ? "checkmark.circle.fill" : "person.crop.circle.badge.questionmark")
                    .foregroundStyle(enrolled ? Brand.statusGreen : .secondary)
                Spacer()
                Button(enrolled ? L("set.face.reenroll") : L("set.face.setup")) {
                    onEnroll(false)
                }
            }
            if enrolled {
                Divider()
                VStack(spacing: 12) {
                    MugshotAppearancePreview(size: 86)
                    Button(L("set.face.append")) { onEnroll(true) }
                        .buttonStyle(MugshotPrimaryButton())
                }
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
            }
            if let r = testResult {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(r.ok ? Brand.statusGreen : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.ok ? L("notify.test.ok") : L("notify.test.fail"))
                            .font(.system(size: 12, weight: .medium))
                        // Le moteur renvoie score, nombre de visages vus et luminosité.
                        // Les afficher évite le « ça ne marche pas » sans indice.
                        Text(r.detail)
                            .font(.system(size: 10.5).monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var lockScreenSection: some View {
        panel {
            HStack {
                Label(lockScreenStatus,
                      systemImage: lockReady ? "lock.open.fill"
                      : (lockConfigured ? "exclamationmark.triangle.fill" : "lock.fill"))
                    .foregroundStyle(lockReady ? Brand.statusGreen
                                     : (lockConfigured ? Color.orange : .secondary))
                Spacer()
                if lockConfigured {
                    Button(L("set.lockscreen.disable"), action: disableLockScreenUnlock)
                } else {
                    Button(L("set.lockscreen.configure"), action: configureLockScreenUnlock)
                }
            }
            Text(L("set.lockscreen.desc"))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if lockConfigured && !accessibilityTrusted {
                Button(action: openAccessibilitySettings) {
                    Label(L("set.lockscreen.accessibility.short"), systemImage: "hand.raised.fill")
                }
                .buttonStyle(.link).tint(.orange)
            }
            if lockConfigured {
                Divider()
                Text(L("set.lockscreen.lid.behavior"))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if settings.hud {
                    Text(L("set.lockscreen.click.behavior"))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Toggle(isOn: $settings.scanOnHover) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("set.lockscreen.hover"))
                            Text(L("set.lockscreen.hover.help"))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.toggleStyle(.switch).tint(Brand.green)
                }
                Toggle(isOn: $settings.scanOnLockInput) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("set.lockscreen.input"))
                        Text(L("set.lockscreen.input.help"))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.toggleStyle(.switch).tint(Brand.green)
                if settings.scanOnLockInput {
                    LockScreenShortcutRecorder(shortcut: $settings.lockScreenShortcut)
                }
                if settings.hud {
                    LockScreenDisplaysView(displays: fusionDisplays,
                                           selection: $settings.lockHUDDisplay.onChange(applyDaemon))
                }
            }
        }
    }

    private var lockScreenStatus: String {
        if lockReady { return L("set.lockscreen.on") }
        if lockConfigured && !enrolled { return L("set.face.no") }
        if lockConfigured { return L("set.lockscreen.permission") }
        return L("set.lockscreen.off")
    }

    // ---- section comportement ----
    private var behaviourSection: some View {
        panel {
            VStack(alignment: .leading, spacing: 16) {
                Toggle(isOn: $settings.modal.onChange(applyDaemon)) {
                    Text(L("set.behavior.modal"))
                }.toggleStyle(.switch).tint(Brand.green)

                Toggle(isOn: $settings.hud.onChange(applyDaemon)) {
                    Text(L("set.behavior.hud"))
                }.toggleStyle(.switch).tint(Brand.green)

                if cameras.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L("set.behavior.camera"),
                               selection: $settings.cameraIndex.onChange(applyDaemon)) {
                            Text(L("set.behavior.camera.auto")).tag(-1)
                            ForEach(cameras) { camera in
                                Text(camera.isContinuity
                                     ? String(format: L("set.behavior.camera.iphone"), camera.name)
                                     : camera.name).tag(camera.id)
                            }
                        }
                        Text(L("set.behavior.camera.desc"))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }

                sensitivityControl

                Button {
                    NSWorkspace.shared.open(URL(string:
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                } label: {
                    Label {
                        Text(L("set.behavior.camera.system"))
                    } icon: {
                        MugshotIcon(glyph: .camera, size: 16)
                    }
                }.buttonStyle(.link).tint(Brand.statusGreen)
            }
        }
    }

    /// Trois crans plutôt qu'une similarité cosinus brute : « 0,36 » ne veut rien dire
    /// pour qui n'a pas lu le code. La valeur exacte reste accessible en dessous.
    private var sensitivityControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(L("set.behavior.sensitivity"), selection: Binding(
                get: { Sensitivity.nearest(settings.threshold) },
                set: { settings.threshold = $0.threshold; applyDaemon() }
            )) {
                ForEach(Sensitivity.allCases) { level in
                    Text(L(level.labelKey)).tag(level)
                }
            }
            .pickerStyle(.segmented)

            Text(L(Sensitivity.nearest(settings.threshold).detailKey))
                .font(.system(size: 11)).foregroundStyle(.secondary)

            DisclosureGroup(L("set.behavior.sensitivity.advanced")) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(L("set.behavior.sensitivity"))
                        Spacer()
                        Text(String(format: "%.2f", settings.threshold))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    // Appliqué au relâchement seulement. Avec .onChange, glisser le
                    // curseur redémarrait le moteur à chaque incrément — une dizaine
                    // de processus lancés puis tués, se disputant la même socket.
                    Slider(value: $settings.threshold,
                           in: 0.30...0.50, step: 0.01,
                           onEditingChanged: { editing in
                               if !editing { applyDaemon() }
                           }).tint(Brand.green)
                    Text(L("set.behavior.sensitivity.desc"))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(.top, 6)
            }
            .font(.system(size: 11.5))
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button(L("set.diagnose")) { copyDiagnostics() }
                .buttonStyle(.link).tint(Brand.statusGreen)
            Spacer()
            Button(L("uninstall.action")) { confirmUninstall() }
                .buttonStyle(.link).tint(.red)
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 24).padding(.vertical, 12)
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ---- actions ----
    private func refreshStatus() {
        sudoActive = Status.sudoActive
        enrolled = Status.enrolled
        accessibilityTrusted = LockScreenAccessibility.isTrusted
        hasPassword = settings.screenUnlockEnabled && LoginPasswordStore.isConfigured
    }

    private func applyDaemon() { onApply() }

    private func openAccessibilitySettings() {
        configureLockScreenUnlock()
    }

    private func configureLockScreenUnlock() {
        guard enrolled else {
            showLockScreenAlert(title: L("set.lockscreen.needface"),
                                message: L("set.lockscreen.needface.desc"))
            return
        }

        showingLockSetup = true
    }

    private func resumeLockSetup() {
        guard enrolled, UserDefaults.standard.bool(forKey: LockScreenSetupFlow.pendingKey),
              !showingSetup else { return }
        showingLockSetup = true
    }

    private func disableLockScreenUnlock() {
        settings.screenUnlockEnabled = false
        _ = LoginPasswordStore.delete()
        hasPassword = false
        note = L("set.lockscreen.disabled")
    }

    private func showLockScreenAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("onb.close"))
        alert.runModal()
    }

    private func beginSetup() {
        note = ""
        setup.reset()
        showingSetup = true
        setup.start()
    }

    private func disableSudo() {
        busy = true; note = ""
        // Même piège que la désinstallation : après une installation par le paquet, aucun
        // helper n'est enregistré, l'appel XPC échouait, et le bouton paraissait inerte.
        HelperManager.shared.withHelper({ HelperManager.shared.disableSudo($0) }) { ok, msg in
            busy = false
            refreshStatus()
            if ok {
                note = L("set.msg.sudo.off")
                return
            }
            // Un échec ici mérite une alerte : l'utilisateur vient de demander une
            // action, elle n'a pas eu lieu, et une note grise ne le lui dit pas.
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = L("uninstall.failed.title")
            a.informativeText = msg + "\n\n" + L("uninstall.failed.manual")
            a.addButton(withTitle: L("uninstall.failed.copy"))
            a.addButton(withTitle: L("onb.close"))
            if a.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(
                    "sudo bash \(shq(Paths.script("pam-uninstall-root.sh")))", forType: .string)
            }
        }
    }

    private func runTest() {
        guard !isTesting else { return }
        isTesting = true
        testResult = nil
        DispatchQueue.global().async {
            let r = Run.faceid(["verify"], env: Settings.shared.env)
            let out = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                isTesting = false
                testResult = TestResult(ok: r.code == 0 && out.split(whereSeparator: \.isWhitespace).contains("OK"),
                                        detail: out)
            }
        }
    }

    /// Le rapport que `diagnose.sh` produit, dans le presse-papiers. C'est exactement
    /// ce qu'on demande de coller dans un ticket, et il n'était accessible qu'en
    /// clonant le dépôt.
    private func copyDiagnostics() {
        note = L("set.diagnose.running")
        DispatchQueue.global().async {
            let out = Run.bashUser("bash \(shq(Paths.script("diagnose.sh"))) "
                                   + shq(Bundle.main.bundleURL.path)).out
                + "\n" + LockScreenAccessibility.diagnostic + "\n"
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(out, forType: .string)
                note = L("set.diagnose.copied")
            }
        }
    }

    private func shq(_ s: String) -> String {
        "'\(s.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    // ---- désinstallation ----
    private func confirmUninstall() {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = L("uninstall.confirm.title")
        a.informativeText = L("uninstall.confirm.body")
        a.addButton(withTitle: L("uninstall.confirm.ok"))
        a.addButton(withTitle: L("fda.cancel"))

        // Case décochée par défaut : effacer le visage enrôlé est irréversible, et
        // quelqu'un qui réinstalle demain préfère ne pas recommencer l'enrôlement.
        let box = NSButton(checkboxWithTitle: L("uninstall.confirm.data"),
                           target: nil, action: nil)
        box.state = .off
        a.accessoryView = box

        guard a.runModal() == .alertFirstButtonReturn else { return }

        busy = true
        note = L("uninstall.running")
        Uninstaller.run(deleteData: box.state == .on) { outcome in
            busy = false
            if let failure = outcome.failure {
                // Une alerte, pas une ligne de texte gris au fond de la fenêtre : c'est
                // ce qui donnait l'impression que le bouton ne faisait rien. Et on offre
                // la porte de sortie en terminal, pour ne pas laisser sans recours qui a
                // installé par le paquet.
                note = ""
                refreshStatus()
                let a = NSAlert()
                a.alertStyle = .warning
                a.messageText = L("uninstall.failed.title")
                a.informativeText = failure + "\n\n" + L("uninstall.failed.manual")
                a.addButton(withTitle: L("uninstall.failed.copy"))
                a.addButton(withTitle: L("onb.close"))
                if a.runModal() == .alertFirstButtonReturn {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        "sudo bash \(shq(Paths.script("pam-uninstall-root.sh")))",
                        forType: .string)
                }
                return
            }
            let done = NSAlert()
            done.messageText = L("uninstall.done.title")
            done.informativeText = outcome.steps.map { "• \($0)" }.joined(separator: "\n")
                + "\n\n" + L("uninstall.done.body")
            done.addButton(withTitle: L("uninstall.done.trash"))
            done.addButton(withTitle: L("onb.close"))
            if done.runModal() == .alertFirstButtonReturn {
                Uninstaller.trashAppAndQuit()
            } else {
                Uninstaller.quitOnly()
            }
        }
    }
}

private struct LockScreenShortcutRecorder: View {
    @Binding var shortcut: LockScreenShortcut
    @State private var monitor: Any?
    @State private var pressedModifiers: CGEventFlags = []
    @State private var invalidShortcut = false
    @State private var waitForRelease = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("set.lockscreen.shortcut"))
                Spacer()
                if monitor == nil && shortcut != .defaultShortcut {
                    Button(L("set.lockscreen.shortcut.reset")) { shortcut = .defaultShortcut }
                        .buttonStyle(.link)
                }
                Button {
                    if monitor == nil { startRecording() } else { stopRecording() }
                } label: {
                    if monitor == nil {
                        HStack(spacing: 4) {
                            ForEach(shortcut.keyTitles, id: \.self) { title in
                                Text(title)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Brand.ink)
                                    .padding(.horizontal, 6)
                                    .frame(minWidth: 22, minHeight: 22)
                                    .background(Brand.mint, in: RoundedRectangle(cornerRadius: 5))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 5)
                                            .strokeBorder(Brand.statusGreen.opacity(0.24), lineWidth: 1)
                                    }
                            }
                        }
                    } else {
                        Text(L("set.lockscreen.shortcut.record"))
                            .font(.system(size: 11))
                            .frame(minHeight: 22)
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L("set.lockscreen.shortcut"))
                .accessibilityValue(monitor == nil ? spokenShortcut : L("set.lockscreen.shortcut.record"))
            }
            if invalidShortcut {
                Text(L("set.lockscreen.shortcut.help"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            stopRecording()
        }
    }

    private var spokenShortcut: String {
        shortcut.keyTitles.map { title in
            switch title {
            case "⌥": return L("set.lockscreen.shortcut.option")
            case "⇧": return L("set.lockscreen.shortcut.shift")
            case "⌘": return L("set.lockscreen.shortcut.command")
            default: return title
            }
        }.joined(separator: " + ")
    }

    private func startRecording() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let modifiers = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                .intersection(LockScreenShortcut.modifierMask)
            if event.type == .flagsChanged {
                if waitForRelease {
                    waitForRelease = !modifiers.isEmpty
                    return event
                }
                if modifiers.isEmpty, let selection = LockScreenShortcut(modifiers: pressedModifiers) {
                    shortcut = selection
                    stopRecording()
                } else if modifiers.rawValue.nonzeroBitCount >= pressedModifiers.rawValue.nonzeroBitCount {
                    pressedModifiers = modifiers
                }
                return event
            }
            if event.keyCode == kVK_Escape {
                stopRecording()
            } else if !event.isARepeat {
                pressedModifiers = []
                invalidShortcut = true
                waitForRelease = !modifiers.isEmpty
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pressedModifiers = []
        invalidShortcut = false
        waitForRelease = false
    }
}

private struct MugshotWelcomeMark: View {
    let testing: Bool
    let result: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    @State private var pointer: CGPoint?

    private let markFrame: CGFloat = 136
    private var hovering: Bool { pointer != nil && !reduceMotion && !testing }
    private var attraction: CGSize {
        guard hovering, let pointer else { return .zero }
        let center = markFrame / 2
        return CGSize(width: (pointer.x - center) * 0.05, height: (pointer.y - center) * 0.04 - 1)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            MugshotMascot(size: 132)
                .shadow(color: Brand.statusGreen.opacity(0.16), radius: 12, x: 0, y: 6)
                .rotationEffect(.degrees(reduceMotion || testing || hovering ? 0 : -4))
                .scaleEffect(reduceMotion ? 1 : (arrived ? (hovering ? 1.025 : 1) : 0.95))
                .offset(attraction)
                .frame(width: markFrame, height: markFrame)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard !reduceMotion else { return }
                    switch phase {
                    case .active(let location): pointer = location
                    case .ended: pointer = nil
                    }
                }

            if let result {
                Image(systemName: result ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(result ? Brand.statusGreen : Color.orange)
                    .offset(x: 2, y: 5)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.72), value: arrived)
        .animation(reduceMotion ? nil : .spring(response: 0.27, dampingFraction: 0.82), value: pointer)
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { pointer = nil }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: testing)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72), value: result)
        .onAppear { arrived = true }
        .accessibilityHidden(true)
    }
}

private struct MugshotRowButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Brand.statusGreen.opacity(configuration.isPressed ? 0.09 : hovering ? 0.045 : 0))
            }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
    }
}

/// Crans de sensibilité exposés à l'utilisateur, adossés au seuil cosinus réel.
enum Sensitivity: String, CaseIterable, Identifiable {
    case lenient, balanced, strict

    var id: String { rawValue }

    var threshold: Double {
        switch self {
        case .lenient:  return 0.33
        case .balanced: return 0.36     // référence OpenCV Zoo (0.363)
        case .strict:   return 0.42
        }
    }
    var labelKey: String { "set.sensitivity.\(rawValue)" }
    var detailKey: String { "set.sensitivity.\(rawValue).detail" }

    /// Le cran le plus proche d'un seuil quelconque : un réglage fait au curseur
    /// avancé doit rester représentable dans le sélecteur.
    static func nearest(_ value: Double) -> Sensitivity {
        allCases.min(by: { abs($0.threshold - value) < abs($1.threshold - value) }) ?? .balanced
    }
}

// Petit utilitaire : exécuter une closure quand un Binding change.
extension Binding {
    func onChange(_ action: @escaping () -> Void) -> Binding<Value> {
        Binding(get: { wrappedValue },
                set: { newValue in wrappedValue = newValue; action() })
    }
}
