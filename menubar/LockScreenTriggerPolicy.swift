import Foundation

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
