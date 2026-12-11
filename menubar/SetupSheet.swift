// SetupSheet.swift — les trois autorisations macOS, montrées d'un seul tenant.
//
// macOS en exige trois pour brancher Face ID sur sudo, et aucune ne peut être supprimée
// depuis l'app : autoriser le daemon privilégié, lui donner l'Accès complet au disque,
// écrire la règle PAM. Ce qu'on peut supprimer, c'est l'impression d'échec entre les
// trois — l'utilisateur voit la liste entière dès le départ, chaque ligne se coche seule
// quand il revient des Réglages système, et il n'a jamais à relancer ce qu'il a déjà fait.
import SwiftUI

struct SetupSheet: View {
    @ObservedObject var flow: SetupFlow
    var onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                MugshotIcon(glyph: .terminal, size: 25)
                    .foregroundStyle(Brand.statusGreen)
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text(L("setup.title")).font(.system(size: 23, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(L("setup.intro"))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 18)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(SetupFlow.Step.allCases) { step in
                        row(step)
                        if step != SetupFlow.Step.allCases.last { Divider().padding(.leading, 38) }
                    }
                }
                .padding(.horizontal, 12)
            }
            .background(.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 24)

            HStack {
                if case .failed = flow.state(.rule) {
                    Button(L("onb.retry")) { flow.reset(); flow.start() }
                        .tint(Brand.green)
                }
                Spacer()
                if flow.finished {
                    Button(L("setup.done"), action: onClose)
                        .buttonStyle(MugshotPrimaryButton())
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(L("onb.close"), action: onClose)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.top, 16)
            .padding(.horizontal, 24).padding(.bottom, 22)
        }
        .frame(width: 460, height: 444)
        .background(Brand.surface.ignoresSafeArea())
        .tint(Brand.statusGreen)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: flow.finished)
        .onDisappear { flow.stop() }
    }

    @ViewBuilder private func row(_ step: SetupFlow.Step) -> some View {
        let state = flow.state(step)
        HStack(alignment: .top, spacing: 14) {
            marker(state)
                .frame(width: 24, height: 24)
                .padding(.top, 2)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state)

            VStack(alignment: .leading, spacing: 3) {
                Text(L(step.titleKey))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isDone(state) ? .secondary : .primary)
                Text(detail(step, state))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            // Le raccourci n'apparaît que sur l'étape en attente : proposer d'ouvrir
            // des Réglages qu'on n'a pas encore à toucher est un piège.
            if case .active = state, step != .rule {
                Button(L("setup.open")) { flow.openSystemSettings(for: step) }
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private func marker(_ state: SetupFlow.StepState) -> some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 19)).foregroundStyle(Brand.statusGreen)
        case .active:
            ProgressView().controlSize(.small)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18)).foregroundStyle(.orange)
        case .pending:
            Image(systemName: "circle.dashed")
                .font(.system(size: 18)).foregroundStyle(.tertiary)
        }
    }

    private func isDone(_ s: SetupFlow.StepState) -> Bool {
        if case .done = s { return true }
        return false
    }

    private func detail(_ step: SetupFlow.Step, _ state: SetupFlow.StepState) -> String {
        switch state {
        case .failed(let msg): return msg
        case .active where step == .helper:   return L("setup.step.helper.waiting")
        case .active where step == .fullDisk: return L("setup.step.fda.waiting")
        default: return L(step.detailKey)
        }
    }
}

struct LockScreenSetupSheet: View {
    @ObservedObject var flow: LockScreenSetupFlow
    var onClose: () -> Void
    @State private var password = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            MugshotIcon(glyph: .session, size: 27)
                .foregroundStyle(Brand.statusGreen)
                .accessibilityHidden(true)
            Text(L("lock.setup.title")).font(.system(size: 23, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(L("lock.setup.intro")).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                row(L("lock.setup.camera"), done: flow.step != .camera)
                row(L("set.lockscreen.accessibility.short"), done: flow.step == .password || flow.step == .done)
                row(L("set.lockscreen.password.placeholder"), done: flow.step == .done)
                Divider()
                content
                if !flow.message.isEmpty {
                    Text(flow.message).font(.system(size: 12)).foregroundStyle(.orange)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
            HStack {
                if flow.step != .done {
                    Button(L("lock.setup.later")) { flow.cancel(); password = ""; onClose() }
                        .disabled(flow.saving)
                }
                Spacer()
                if flow.step == .done {
                    Button(L("onb.close"), action: onClose)
                        .buttonStyle(MugshotPrimaryButton())
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(26).frame(width: 430)
        .background(Brand.surface.ignoresSafeArea())
        .tint(Brand.statusGreen)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: flow.step)
        .onAppear { flow.start() }
        .onDisappear { flow.stop(); password = "" }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            flow.refresh()
        }
    }

    private func row(_ title: String, done: Bool) -> some View {
        Label(title, systemImage: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? Brand.statusGreen : Color.secondary)
    }

    @ViewBuilder private var content: some View {
        switch flow.step {
        case .camera:
            Button(L("set.behavior.camera.system")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        case .accessibility:
            Text(L("lock.setup.waiting")).font(.system(size: 12))
            Button(L("set.lockscreen.accessibility.short")) { LockScreenAccessibility.openSettings() }
            Text(L("lock.setup.repair")).font(.system(size: 11)).foregroundStyle(.secondary)
            Button(L("lock.setup.restart"), action: restart)
        case .password:
            Text(L("set.lockscreen.password.desc")).font(.system(size: 12)).foregroundStyle(.secondary)
            SecureField(L("set.lockscreen.password.placeholder"), text: $password)
                .onSubmit(save)
                .disabled(flow.saving)
            Button(L("set.lockscreen.enable"), action: save)
                .buttonStyle(MugshotPrimaryButton()).disabled(password.isEmpty || flow.saving)
        case .done:
            Text(L("set.lockscreen.enabled")).foregroundStyle(Brand.statusGreen)
        }
    }

    private func save() {
        flow.save(password)
        password = ""
    }

    private func restart() {
        // Pending state survives the restart. Arguments are separate shell parameters,
        // so paths containing quotes or spaces cannot change the command.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$1\" --args --setup",
                             "mugshot-restart", Bundle.main.bundleURL.path]
        do {
            try process.run()
            flow.stop()
            AppController.suppressQuitWarning = true
            NSApp.terminate(nil)
        } catch { flow.refresh() }
    }
}
