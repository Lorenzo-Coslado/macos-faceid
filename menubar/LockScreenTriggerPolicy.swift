import Foundation
import CoreGraphics

struct LockScreenTriggerPolicy {
    private(set) var isLocked = false
    private(set) var lidClosed: Bool?
    private var openingDeadline: TimeInterval?
    private var generation: UInt64 = 0
    private var activeAttempt: UInt64?

    var isBusy: Bool { activeAttempt != nil }
    var hasPendingOpening: Bool { openingDeadline != nil }

    mutating func setLocked(_ locked: Bool) {
        guard isLocked != locked else { return }
        isLocked = locked
        if !locked { invalidate() }
    }

    @discardableResult
    mutating func observeLid(closed: Bool?, now: TimeInterval, resuming: Bool = false) -> Bool {
        let previous = lidClosed
        lidClosed = closed
        if closed == true && previous != true { invalidate() }
        if closed == false && previous == true && (isLocked || resuming) {
            // A rapid reopen can precede completion of the previous daemon request.
            openingDeadline = now + (isLocked && isBusy ? 8 : 3)
        }
        if closed == nil { openingDeadline = nil }
        return closed != previous
    }

    mutating func expireOpening(now: TimeInterval) {
        if let deadline = openingDeadline, now >= deadline { openingDeadline = nil }
    }

    mutating func discardOpening() { openingDeadline = nil }

    mutating func invalidate() {
        generation &+= 1
        discardOpening()
    }

    mutating func beginAutomatic(now: TimeInterval) -> UInt64? {
        expireOpening(now: now)
        guard hasPendingOpening, let attempt = begin() else { return nil }
        discardOpening()
        return attempt
    }

    mutating func beginManual() -> UInt64? {
        guard let attempt = begin() else { return nil }
        discardOpening()
        return attempt
    }

    private mutating func begin() -> UInt64? {
        guard isLocked, !isBusy else { return nil }
        generation &+= 1
        activeAttempt = generation
        return generation
    }

    func isCurrent(_ attempt: UInt64) -> Bool {
        isLocked && generation == attempt && activeAttempt == attempt
    }

    mutating func finish(_ attempt: UInt64) {
        if activeAttempt == attempt { activeAttempt = nil }
    }
}

struct LockScreenShortcut: Codable, Equatable {
    static let modifierMask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    static let defaultShortcut = LockScreenShortcut(modifiers: .maskShift)!

    private let modifierBits: UInt64

    var modifiers: CGEventFlags { CGEventFlags(rawValue: modifierBits) }
    var keyTitles: [String] {
        let names: [(CGEventFlags, String)] = [(.maskControl, "CTRL"), (.maskAlternate, "⌥"),
                                                (.maskShift, "⇧"), (.maskCommand, "⌘")]
        return names.compactMap { flag, name in modifiers.contains(flag) ? name : nil }
    }

    init?(modifiers: CGEventFlags) {
        let flags = modifiers.intersection(Self.modifierMask)
        guard !flags.isEmpty else { return nil }
        modifierBits = flags.rawValue
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: StoredKey.self)
        let modifiers = CGEventFlags(rawValue: try values.decode(UInt64.self, forKey: .modifierBits))
        // The lock screen can expose modifiers while withholding the identity of ordinary keys.
        guard try values.decodeIfPresent(UInt16.self, forKey: .keyCode) == nil,
              let shortcut = Self(modifiers: modifiers) else {
            throw DecodingError.dataCorruptedError(forKey: .modifierBits, in: values, debugDescription: "Invalid lock-screen shortcut")
        }
        self = shortcut
    }

    private enum StoredKey: String, CodingKey { case modifierBits, keyCode }
}

struct LockScreenInput {
    let keyPresses: UInt32
    let clicks: UInt32
    let modifiers: CGEventFlags
}

struct LockScreenInputTrigger {
    private let shortcut: LockScreenShortcut
    let keyPressCountAtLock: UInt32
    private var previous: LockScreenInput
    private var shortcutPressed = false
    private var pendingUntil: TimeInterval?
    private(set) var isWaiting = true

    init(initial: LockScreenInput, shortcut: LockScreenShortcut = .defaultShortcut) {
        self.shortcut = shortcut
        keyPressCountAtLock = initial.keyPresses
        previous = initial
    }

    mutating func resetGesture(after input: LockScreenInput) {
        // Drop input from the completed scan and preserve the original keyboard baseline.
        previous = input
        pendingUntil = nil
        shortcutPressed = false
        if input.keyPresses != keyPressCountAtLock { isWaiting = false }
    }

    mutating func observe(_ input: LockScreenInput, now: TimeInterval, canScan: Bool) -> Bool {
        guard isWaiting else { return false }
        // Any non-modifier input could be part of the password in loginwindow.
        guard input.keyPresses == keyPressCountAtLock else { isWaiting = false; return false }
        defer { previous = input }
        if let pendingUntil, now >= pendingUntil { self.pendingUntil = nil }
        let modifiersMatch = input.modifiers == shortcut.modifiers
        let extraModifiers = input.modifiers.subtracting(shortcut.modifiers)
        if modifiersMatch, previous.modifiers != shortcut.modifiers,
           previous.modifiers.subtracting(shortcut.modifiers).isEmpty {
            shortcutPressed = true
        }
        if !extraModifiers.isEmpty { shortcutPressed = false }
        let keyboardReleased = input.modifiers.isEmpty
        let shortcutTapped = shortcutPressed && keyboardReleased
        if shortcutTapped { shortcutPressed = false }
        if pendingUntil == nil && (shortcutTapped || input.clicks != previous.clicks) {
            pendingUntil = now + 2 // A click can bring up a sleeping display.
        }
        guard pendingUntil != nil, canScan, keyboardReleased else { return false }
        pendingUntil = nil
        shortcutPressed = false
        return true
    }
}
