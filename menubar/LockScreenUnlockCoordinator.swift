// Déverrouillage de session à la manière de Sapphire : Mugshot reconnaît le visage
// dans la session utilisateur, puis saisit le mot de passe dans loginwindow au moyen
// d'événements clavier HID. Ce n'est pas une intégration au Face ID système.
import AppKit
import ApplicationServices
import Combine
import IOKit
import Foundation
import Security
import Darwin

@_silgen_name("CGSessionCopyCurrentDictionary")
private func CGSessionCopyCurrentDictionary() -> CFDictionary?

enum LockScreenDestination {
    static func sessionIsEligible(_ values: [String: Any], userID: uid_t = getuid()) -> Bool {
        values["CGSSessionScreenIsLocked"] as? Bool == true
            && values[kCGSessionOnConsoleKey as String] as? Bool == true
            && values[kCGSessionLoginDoneKey as String] as? Bool == true
            && (values[kCGSessionUserIDKey as String] as? NSNumber)?.uint32Value == userID
    }

    static var sessionIsEligible: Bool {
        guard let values = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return sessionIsEligible(values)
    }

    static func current() -> pid_t? {
        guard sessionIsEligible else { return nil }
        let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow")
            .filter { !$0.isTerminated && $0.executableURL?.path == "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow" }
        guard candidates.count == 1, let application = candidates.first else { return nil }
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple and identifier \"com.apple.loginwindow\"" as CFString,
                                             [], &requirement) == errSecSuccess,
              let requirement,
              SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: application.processIdentifier] as CFDictionary,
                                            [], &code) == errSecSuccess,
              let code,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { return nil }
        return application.processIdentifier
    }
}

/// Re-check after Keychain retrieval: consent, session or target may have changed
/// while the secret was being read. The sender receives an explicit process ID.
enum LockScreenPasswordDelivery {
    @discardableResult
    static func deliver(load: () -> Data?, target: () -> pid_t?,
                        canDeliver: () -> Bool = { true }, post: (Data, pid_t) -> Void) -> Bool {
        guard let destination = target(), canDeliver(), var data = load() else { return false }
        defer { data.resetBytes(in: 0..<data.count) }
        guard target() == destination, canDeliver() else { return false }
        post(data, destination)
        return true
    }
}

enum LockScreenAccessibility {
    private static var didRequest = false
    // macOS can report AX=true while PostEvent=false for a valid Accessibility
    // grant. Either positive authorization is sufficient; two negatives block.
    static var isTrusted: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }

    @discardableResult
    static func request() -> Bool {
        if isTrusted { return true }
        // A rejected/stale TCC entry must not cause a fresh system alert on every
        // Configure click. Polling uses preflight only; one request per process.
        guard !didRequest else { return false }
        didRequest = true
        return CGRequestPostEventAccess()
    }

    static func openSettings() {
        guard let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    static var diagnostic: String {
        "Accessibility AX=\(AXIsProcessTrusted()); keyboard posting=\(CGPreflightPostEventAccess()); accepted=\(isTrusted); app=\(Bundle.main.bundleURL.path)"
    }
}

private extension LockScreenInput {
    static var keyPressCount: UInt32 { CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown) }

    static var current: Self {
        let flags = CGEventSource.flagsState(.hidSystemState).intersection(LockScreenShortcut.modifierMask)
        return Self(keyPresses: keyPressCount,
                    clicks: CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown)
                        &+ CGEventSource.counterForEventType(.hidSystemState, eventType: .rightMouseDown)
                        &+ CGEventSource.counterForEventType(.hidSystemState, eventType: .otherMouseDown),
                    modifiers: flags)
    }
}

final class LockScreenUnlockCoordinator {
    // IOPM.h declares kIOPMMessageClamshellStateChange and kClamshellStateBit,
    // but the Swift SDK module does not import these symbols.
    private static let clamshellStateChange: UInt32 = 0xe0034100
    private static let clamshellClosedBit: UInt = 1
    private var policy = LockScreenTriggerPolicy()
    private var running = false
    private var systemSleeping = false
    private var wakeGraceUntil: TimeInterval = 0
    private var lidService: io_service_t = 0
    private var lidObserver: io_object_t = 0
    private var lidNotifications: IONotificationPortRef?
    private var settingsObserver: AnyCancellable?
    private var refreshWork: DispatchWorkItem?
    private var standby: (process: Process, input: Pipe, preference: String, hover: Bool)?
    private var rearmAfter: TimeInterval = 0
    private var lockInputTrigger: LockScreenInputTrigger?
    private var lockInputTimer: Timer?

    func start() {
        guard !running else { return }
        running = true
        systemSleeping = false
        wakeGraceUntil = 0
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(receivedSessionLocked),
                                name: .init("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(receivedScreenUnlocked),
                                name: .init("com.apple.screenIsUnlocked"), object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(receivedSystemSleep),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(receivedSystemWake),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(receivedDisplaySleep),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(receivedScreenLocked),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(receivedScreenUnlocked),
                              name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(receivedScreenLocked),
                              name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(receivedDisplayChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        settingsObserver = Settings.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        startObservingLid()
        refresh()
    }

    func stop() {
        running = false
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        settingsObserver = nil
        refreshWork?.cancel()
        stopStandby()
        resetLockInput()
        policy.setLocked(false)
        policy.invalidate()
        if lidObserver != 0 { IOObjectRelease(lidObserver); lidObserver = 0 }
        if let lidNotifications { IONotificationPortDestroy(lidNotifications) }
        lidNotifications = nil
        if lidService != 0 { IOObjectRelease(lidService); lidService = 0 }
    }

    private func startObservingLid() {
        lidService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard lidService != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        lidNotifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        IOServiceAddInterestNotification(port, lidService, kIOGeneralInterest, { context, _, type, argument in
            guard type == LockScreenUnlockCoordinator.clamshellStateChange, let context else { return }
            let coordinator = Unmanaged<LockScreenUnlockCoordinator>.fromOpaque(context).takeUnretainedValue()
            let closed = (UInt(bitPattern: argument) & LockScreenUnlockCoordinator.clamshellClosedBit) != 0
            coordinator.refresh(lidSnapshot: closed)
        }, Unmanaged.passUnretained(self).toOpaque(), &lidObserver)
    }

    private func currentLidState() -> Bool? {
        guard lidService != 0 else { return nil }
        return IORegistryEntryCreateCFProperty(lidService, "AppleClamshellState" as CFString,
                                               kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    @objc private func receivedScreenLocked() {
        // Both loginwindow and the display may still be settling at notification time.
        DispatchQueue.main.async { self.refresh(retries: 8) }
    }

    @objc private func receivedSessionLocked() {
        DispatchQueue.main.async {
            if self.running && Settings.shared.scanOnLockInput && self.lockInputTrigger == nil {
                let shortcut = Settings.shared.lockScreenShortcut
                self.lockInputTrigger = LockScreenInputTrigger(initial: .current, shortcut: shortcut)
            }
            self.refresh(retries: 8)
        }
    }

    @objc private func receivedDisplayChange() {
        DispatchQueue.main.async { self.refresh() }
    }

    @objc private func receivedScreenUnlocked() {
        DispatchQueue.main.async {
            self.wakeGraceUntil = 0
            self.policy.setLocked(false)
            self.invalidateAppearance()
            self.resetLockInput()
        }
    }

    @objc private func receivedSystemSleep() {
        let closed = currentLidState()
        let prepare = {
            self.systemSleeping = true
            self.wakeGraceUntil = 0
            if let closed, closed || self.policy.lidClosed != true {
                self.policy.observeLid(closed: closed, now: ProcessInfo.processInfo.systemUptime)
            }
            self.invalidateAppearance()
        }
        if Thread.isMainThread { prepare() } else { DispatchQueue.main.async(execute: prepare) }
    }

    @objc private func receivedDisplaySleep() {
        DispatchQueue.main.async { self.invalidateAppearance() }
    }

    @objc private func receivedSystemWake() {
        DispatchQueue.main.async {
            if self.systemSleeping && self.policy.lidClosed == true {
                self.wakeGraceUntil = ProcessInfo.processInfo.systemUptime + 3
            }
            self.systemSleeping = false
            self.refresh(retries: 8)
        }
    }

    private func invalidateAppearance() {
        policy.invalidate()
        refreshWork?.cancel()
        stopStandby()
    }

    private var sessionCanScan: Bool {
        Settings.shared.screenUnlockEnabled && LockScreenDestination.sessionIsEligible
            && Status.enrolled && LockScreenAccessibility.isTrusted && LoginPasswordStore.isConfigured
    }

    private func refresh(retries: Int = 0, lidSnapshot: Bool? = nil) {
        guard running else { return }
        let wasLocked = policy.isLocked
        policy.setLocked(sessionCanScan)
        if !Settings.shared.scanOnLockInput || (wasLocked && !policy.isLocked) { resetLockInput() }
        startLockInputTimerIfNeeded()
        let now = ProcessInfo.processInfo.systemUptime
        let closed = lidSnapshot ?? currentLidState()
        if policy.observeLid(closed: closed, now: now, resuming: systemSleeping || now < wakeGraceUntil),
           closed == true { stopStandby() }
        policy.expireOpening(now: now)
        guard policy.isLocked, !systemSleeping, FusionDisplay.hasAwakeScreen else {
            stopStandby()
            if retries > 0 || policy.hasPendingOpening { scheduleRefresh(retries: max(0, retries - 1), delay: 0.25) }
            return
        }
        guard !policy.isBusy else { return }
        if let attempt = policy.beginAutomatic(now: now) {
            scan(attempt)
        } else if now < rearmAfter {
            scheduleRefresh(delay: rearmAfter - now)
        } else {
            showStandby()
        }
    }

    private func scheduleRefresh(retries: Int = 0, delay: TimeInterval) {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh(retries: retries) }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func pollLockInput() {
        guard Settings.shared.scanOnLockInput, LockScreenDestination.sessionIsEligible else {
            resetLockInput()
            return
        }
        let input = LockScreenInput.current
        let now = ProcessInfo.processInfo.systemUptime
        let canScan = !systemSleeping && !policy.isBusy && !policy.hasPendingOpening
            && now >= rearmAfter && FusionDisplay.hasAwakeScreen
        let requested = lockInputTrigger?.observe(input, now: now, canScan: canScan) == true
        if lockInputTrigger?.isWaiting != true { stopLockInputTimer() }
        guard requested, sessionCanScan, let attempt = policy.beginManual() else { return }
        scan(attempt, protectingKeyPressCount: input.keyPresses)
    }

    private func startLockInputTimerIfNeeded() {
        guard policy.isLocked, !policy.isBusy, lockInputTrigger?.isWaiting == true, lockInputTimer == nil else { return }
        let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in self?.pollLockInput() }
        lockInputTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopLockInputTimer() {
        lockInputTimer?.invalidate()
        lockInputTimer = nil
    }

    private func resetLockInput() {
        stopLockInputTimer()
        lockInputTrigger = nil
    }

    private func showStandby() {
        let settings = Settings.shared
        guard settings.hud else { stopStandby(); return }
        let preference = settings.lockHUDDisplay
        let hover = settings.scanOnHover
        if let standby, standby.preference == preference, standby.hover == hover { return }
        stopStandby()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Paths.helpersDir).appendingPathComponent("faceid-hud")
        process.arguments = hover ? ["--lock", "--standby", "--hover"] : ["--lock", "--standby"]
        var env = ProcessInfo.processInfo.environment
        env.merge(Paths.childEnv) { _, value in value }
        env[FusionDisplay.preferenceKey] = preference
        process.environment = env
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.terminationHandler = { [weak self] child in
            let reply = output.fileHandleForReading.readDataToEndOfFile()
            let requested = child.terminationStatus == 0 && reply == Data("SCAN\n".utf8)
            DispatchQueue.main.async {
                guard let self, self.standby?.process === child else { return }
                self.stopStandby()
                guard requested, self.running, !self.systemSleeping, self.sessionCanScan,
                      Settings.shared.hud, FusionDisplay.hasAwakeScreen,
                      let attempt = self.policy.beginManual() else { return }
                // Fusion may receive a click before the global input timer does.
                let keyPressCount = Settings.shared.scanOnLockInput
                    ? (self.lockInputTrigger?.keyPressCountAtLock ?? LockScreenInput.keyPressCount)
                    : nil
                self.scan(attempt, protectingKeyPressCount: keyPressCount)
            }
        }
        do {
            try process.run()
            standby = (process, input, preference, hover)
        } catch {
            NSLog("Mugshot: unable to open the lock-screen Fusion control: \(error)")
        }
    }

    private func stopStandby() {
        guard let standby else { return }
        self.standby = nil
        try? standby.input.fileHandleForWriting.close()
    }

    private func scan(_ attempt: UInt64, protectingKeyPressCount: UInt32? = nil) {
        stopStandby()
        stopLockInputTimer()
        let env = Settings.shared.env
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Run.faceid(["verify", "--lock"], env: env)
            DispatchQueue.main.async {
                self.completeScan(attempt, result: result, protectingKeyPressCount: protectingKeyPressCount)
            }
        }
    }

    private func completeScan(_ attempt: UInt64, result: (code: Int32, out: String), protectingKeyPressCount: UInt32?) {
        refresh()
        let current = policy.isCurrent(attempt)
        if current, result.code == 0,
           result.out.split(whereSeparator: \.isWhitespace).contains("OK") {
            LockScreenPasswordDelivery.deliver(load: LoginPasswordStore.load, target: {
                guard self.policy.isCurrent(attempt), !self.systemSleeping, self.sessionCanScan,
                      FusionDisplay.hasAwakeScreen else { return nil }
                return LockScreenDestination.current()
            }, canDeliver: {
                guard let protectingKeyPressCount else { return true }
                return Settings.shared.scanOnLockInput && LockScreenInput.keyPressCount == protectingKeyPressCount
            }, post: Self.postPassword)
        }
        policy.finish(attempt)
        guard running else { return }
        if lockInputTrigger?.isWaiting == true {
            lockInputTrigger?.resetGesture(after: .current)
        }
        if !current && policy.hasPendingOpening {
            refresh()
            return
        }
        // Give the daemon's success/failure animation time to retract before rearming.
        rearmAfter = ProcessInfo.processInfo.systemUptime + 1.65
        startLockInputTimerIfNeeded()
        scheduleRefresh(delay: 1.65)
    }

    private static func postPassword(_ data: Data, to destination: pid_t) {
        guard let password = String(data: data, encoding: .utf8),
              let source = CGEventSource(stateID: .hidSystemState)
        else { return }

        var characters = Array(password.utf16)
        defer {
            for index in characters.indices { characters[index] = 0 }
        }

        if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
            down.keyboardSetUnicodeString(
                stringLength: characters.count,
                unicodeString: &characters
            )
            down.postToPid(destination)
        }
        CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)?
            .postToPid(destination)
        CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: true)?
            .postToPid(destination)
        CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: false)?
            .postToPid(destination)
    }

}
