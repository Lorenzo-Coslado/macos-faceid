// Branding.swift — couleurs, logo, chemins, réglages persistants, exécution.
import SwiftUI
import AppKit
import AVFoundation

/// Texte localisé (Localizable.strings, repli anglais).
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Exécute une closure sur le thread principal (obligatoire pour AppKit /
/// NSAppleScript avec privilèges admin) et retourne son résultat.
func onMain<T>(_ work: @escaping () -> T) -> T {
    if Thread.isMainThread { return work() }
    return DispatchQueue.main.sync(execute: work)
}

enum Paths {
    static let bundleRes = Bundle.main.resourceURL

    /// Binaire autonome `faceid` s'il est embarqué → mode DISTRIBUÉ (bundle).
    static var faceidBinary: String? {
        guard let r = bundleRes else { return nil }
        let p = r.appendingPathComponent("faceid/faceid").path
        return FileManager.default.fileExists(atPath: p) ? p : nil
    }
    static var bundled: Bool { faceidBinary != nil }

    // Mode DÉVELOPPEMENT : racine du projet (Info.plist ou fallback).
    static let root = Bundle.main.infoDictionary?["FaceIDProjectRoot"] as? String
        ?? (NSHomeDirectory() as NSString).appendingPathComponent("Dev/macos-faceid")
    static var python: String { "\(root)/.venv/bin/python" }

    private static func res(_ s: String) -> String {
        bundleRes!.appendingPathComponent(s).path
    }
    static var helpersDir: String { bundled ? res("helpers") : "\(root)/helpers" }
    static var assetsDir: String { bundled ? res("assets") : "\(root)/assets" }
    static var modelsDir: String { bundled ? res("models") : "\(supportDir)/models" }
    static var scriptsDir: String { bundled ? res("scripts") : "\(root)/scripts" }
    static var pamModule: String {
        bundled ? res("pam/pam_faceid.so") : "\(root)/pam/pam_faceid.so"
    }

    static var i18nDir: String { bundled ? res("i18n") : "\(root)/i18n" }

    static func script(_ n: String) -> String { "\(scriptsDir)/\(n)" }
    static var supportDir: String {
        NSString(string: "~/Library/Application Support/faceid").expandingTildeInPath
    }

    /// Env passé aux process enfants pour trouver les ressources du bundle.
    ///
    /// `FACEID_LANG` transmet la localisation que macOS a retenue pour l'app : le
    /// moteur n'a pas de bundle et ne peut pas la résoudre lui-même, si bien qu'il
    /// affichait ses invites en français quelle que soit la langue du système.
    static var childEnv: [String: String] {
        var e = ["FACEID_LANG": Bundle.main.preferredLocalizations.first ?? "en",
                 "FACEID_I18N": i18nDir]
        if bundled {
            e["FACEID_HELPERS_DIR"] = helpersDir
            e["FACEID_ASSETS_DIR"] = assetsDir
            e["FACEID_MODELS_DIR"] = modelsDir
        }
        return e
    }
}

/// Caméras disponibles, dans l'ordre où le moteur les indexe.
enum Cameras {
    struct Device: Identifiable {
        let id: Int          // index passé au moteur via FACEID_CAMERA
        let name: String
        let isContinuity: Bool
    }

    /// Même énumération que helpers/camera-list, pour que les index concordent.
    static func list() -> [Device] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        if #available(macOS 14.0, *) { types.append(.continuityCamera) }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: types, mediaType: .video, position: .unspecified)
        return session.devices.enumerated().map { index, device in
            var continuity = device.modelID.contains("iPhone") || device.modelID.contains("iPad")
            if #available(macOS 14.0, *), device.deviceType == .continuityCamera { continuity = true }
            return Device(id: index, name: device.localizedName, isContinuity: continuity)
        }
    }
}

enum Brand {
    static let green = Color(red: 0.525, green: 0.910, blue: 0.541)
    static let greenNS = NSColor(red: 0.525, green: 0.910, blue: 0.541, alpha: 1)
    static let ink = Color(red: 0.06, green: 0.06, blue: 0.07)
    static let statusGreen = Color(red: 0.10, green: 0.40, blue: 0.20)
    static let paper = Color(red: 0.982, green: 0.985, blue: 0.983)
    static let mint = Color(red: 0.92, green: 0.968, blue: 0.939)

    static var actionFill: LinearGradient {
        LinearGradient(colors: [
            Color(red: 0.88, green: 0.95, blue: 0.89),
            Color(red: 0.81, green: 0.91, blue: 0.83)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var surface: some View {
        ZStack {
            LinearGradient(colors: [.white, paper], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [mint, mint.opacity(0)], center: .init(x: 0.38, y: 0.03),
                           startRadius: 10, endRadius: 305)
            RadialGradient(colors: [Color(red: 0.87, green: 0.95, blue: 0.92).opacity(0.48), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 260)
            if let grain {
                Image(decorative: grain, scale: 2)
                    .resizable(resizingMode: .tile)
                    .interpolation(.none)
                    .blendMode(.softLight)
                    .opacity(0.09)
            }
        }
        .compositingGroup()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // One cached tile, independent of the window size and its animation frames.
    private static let grain: CGImage? = {
        let side = 256
        var state: UInt64 = 1717
        let pixels = (0..<(side * side)).map { _ in
            state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
            return UInt8(truncatingIfNeeded: state >> 32)
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

struct MugshotPrimaryButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 31)
            .padding(.vertical, 2)
            .background(Brand.actionFill.opacity(isEnabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Brand.statusGreen.opacity(configuration.isPressed ? 0.22 : 0.09))
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.23, dampingFraction: 0.72),
                       value: configuration.isPressed)
    }
}

/// Réglages persistés (UserDefaults) et poussés au daemon via l'environnement.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var threshold: Double { didSet { d.set(threshold, forKey: "faceid.threshold") } }
    @Published var modal: Bool { didSet { d.set(modal, forKey: "faceid.modal") } }
    @Published var hud: Bool { didSet { d.set(hud, forKey: "faceid.hud") } }
    @Published var screenUnlockEnabled: Bool {
        didSet { d.set(screenUnlockEnabled, forKey: "faceid.screenUnlock") }
    }
    @Published var scanOnHover: Bool { didSet { d.set(scanOnHover, forKey: "faceid.scanOnHover") } }
    @Published var scanOnLockInput: Bool { didSet { d.set(scanOnLockInput, forKey: "faceid.scanOnLockInput") } }
    @Published var lockScreenShortcut: LockScreenShortcut {
        didSet { d.set(try? JSONEncoder().encode(lockScreenShortcut), forKey: "faceid.lockScreenShortcut") }
    }
    @Published var lockHUDDisplay: String { didSet { d.set(lockHUDDisplay, forKey: "faceid.lockHUDDisplay") } }
    /// Index de la caméra, ou -1 pour laisser le moteur choisir (il évite alors
    /// l'iPhone appairé, que macOS expose comme caméra et place parfois en premier).
    @Published var cameraIndex: Int { didSet { d.set(cameraIndex, forKey: "faceid.camera") } }

    private init() {
        threshold = d.object(forKey: "faceid.threshold") as? Double ?? 0.36
        modal = d.object(forKey: "faceid.modal") as? Bool ?? false
        hud = d.object(forKey: "faceid.hud") as? Bool ?? true
        screenUnlockEnabled = d.object(forKey: "faceid.screenUnlock") as? Bool ?? false
        scanOnHover = d.object(forKey: "faceid.scanOnHover") as? Bool ?? false
        scanOnLockInput = d.bool(forKey: "faceid.scanOnLockInput")
        lockScreenShortcut = d.data(forKey: "faceid.lockScreenShortcut")
            .flatMap { try? JSONDecoder().decode(LockScreenShortcut.self, from: $0) } ?? .defaultShortcut
        lockHUDDisplay = d.string(forKey: "faceid.lockHUDDisplay") ?? FusionDisplay.automatic
        cameraIndex = d.object(forKey: "faceid.camera") as? Int ?? -1
    }

    var env: [String: String] {
        var e = ["FACEID_THRESHOLD": String(format: "%.2f", threshold),
                 "FACEID_MODAL": modal ? "1" : "0",
                 "FACEID_HUD": hud ? "1" : "0",
                 FusionDisplay.preferenceKey: lockHUDDisplay]
        if cameraIndex >= 0 { e["FACEID_CAMERA"] = String(cameraIndex) }
        return e
    }
}

enum Status {
    static var enrolled: Bool {
        FileManager.default.fileExists(atPath: "\(Paths.supportDir)/embeddings.npy")
    }
    static var sudoActive: Bool {
        guard let s = try? String(contentsOfFile: "/etc/pam.d/sudo_local", encoding: .utf8)
        else { return false }
        return s.contains("pam_faceid")
    }
}

enum Run {
    /// (exécutable, arguments) pour une sous-commande faceid, selon le mode.
    /// Bundle : binaire embarqué `faceid <sub>`. Dev : `python -m faceid.<module>`.
    static func faceidCmd(_ sub: [String]) -> (String, [String]) {
        if let bin = Paths.faceidBinary { return (bin, sub) }
        let cmd = sub.first ?? "daemon"
        let rest = Array(sub.dropFirst())
        let mod: String
        switch cmd {
        case "verify":   mod = "faceid.verify_client"
        case "enroll":   mod = "faceid.enroll"
        case "selftest": mod = "faceid.selftest"
        default:         mod = "faceid.daemon"
        }
        return (Paths.python, ["-m", mod] + rest)
    }

    /// Lance une sous-commande faceid en bloquant, retourne (code, sortie).
    @discardableResult
    static func faceid(_ sub: [String], env: [String: String] = [:]) -> (code: Int32, out: String) {
        let (exe, args) = faceidCmd(sub)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var e = ProcessInfo.processInfo.environment
        e.merge(Paths.childEnv) { _, n in n }
        e.merge(env) { _, n in n }
        p.environment = e
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// Exécute une commande shell en root via le prompt admin natif de macOS.
    /// On lance `osascript` comme SOUS-PROCESSUS : le prompt SecurityAgent est
    /// géré hors de l'app (aucun NSAppleScript in-process, aucun risque de crash).
    static func admin(_ command: String) -> (ok: Bool, msg: String) {
        let esc = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(esc)\" with administrator privileges"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (false, "\(error)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let out = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // code 0 = OK ; sinon annulation (-128) ou erreur du script.
        return (p.terminationStatus == 0, out)
    }

    static func bashUser(_ command: String) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-lc", command]
        if !Paths.bundled { p.currentDirectoryURL = URL(fileURLWithPath: Paths.root) }
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
