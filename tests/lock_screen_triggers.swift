import Foundation
import CoreGraphics

@main
struct LockScreenTriggerTests {
    static func main() {
        var policy = LockScreenTriggerPolicy()
        policy.observeLid(closed: false, now: 0)
        policy.setLocked(true)
        precondition(policy.beginAutomatic(now: 16) == nil, "Lock and elapsed time must leave the camera off")
        let manual = policy.beginManual()!
        precondition(policy.beginManual() == nil, "Only one scan may run")
        policy.finish(manual)

        policy.setLocked(false)
        policy.observeLid(closed: true, now: 17)
        policy.observeLid(closed: false, now: 18)
        policy.setLocked(true)
        precondition(policy.beginAutomatic(now: 18) == nil, "Opening while unlocked must not arm a later manual lock")
        policy.setLocked(false)
        policy.observeLid(closed: true, now: 18)
        policy.observeLid(closed: false, now: 18, resuming: true)
        precondition(policy.beginAutomatic(now: 18) == nil, "Wait until the session actually locks")
        policy.setLocked(true)
        let opening = policy.beginAutomatic(now: 19)!
        policy.observeLid(closed: false, now: 19)
        policy.finish(opening)
        precondition(policy.beginAutomatic(now: 19) == nil, "Duplicate resume signals must not retry")

        let stale = policy.beginManual()!
        policy.setLocked(false)
        policy.setLocked(true)
        precondition(!policy.isCurrent(stale), "An old scan cannot deliver its result to a new lock")
        precondition(policy.beginManual() == nil, "Wait for an invalidated scan to finish")
        policy.finish(stale)
        let fresh = policy.beginManual()!
        policy.finish(stale)
        precondition(policy.isCurrent(fresh), "A late completion cannot clear a new scan")
        policy.observeLid(closed: true, now: 20)
        precondition(!policy.isCurrent(fresh), "Closing the lid invalidates an in-flight scan")
        policy.finish(fresh)
        policy.observeLid(closed: false, now: 21)
        precondition(policy.beginAutomatic(now: 30) == nil, "A stale open must expire")
        policy.observeLid(closed: true, now: 31)
        policy.observeLid(closed: nil, now: 32)
        policy.observeLid(closed: false, now: 33)
        precondition(policy.beginAutomatic(now: 33) == nil, "An unknown lid state must not start a scan")
        let interrupted = policy.beginManual()!
        policy.observeLid(closed: true, now: 40)
        policy.observeLid(closed: false, now: 41)
        precondition(policy.beginAutomatic(now: 42) == nil, "Do not overlap the previous daemon request")
        policy.finish(interrupted)
        precondition(policy.beginAutomatic(now: 46) != nil, "Preserve a confirmed reopening while the old scan drains")

        func input(keys: UInt32 = 3, clicks: UInt32 = 7, shift: Bool = false,
                   modifiers: CGEventFlags = []) -> LockScreenInput {
            LockScreenInput(keyPresses: keys, clicks: clicks, modifiers: shift ? modifiers.union(.maskShift) : modifiers)
        }
        var interaction = LockScreenInputTrigger(initial: input(modifiers: [.maskCommand, .maskControl]))
        precondition(!interaction.observe(input(), now: 1, canScan: true), "Releasing the lock shortcut is not a trigger")
        precondition(!interaction.observe(input(shift: true), now: 2, canScan: true))
        precondition(interaction.observe(input(), now: 2.1, canScan: true), "A Shift tap should trigger on release")
        interaction.resetGesture(after: input(clicks: 8, shift: true))
        precondition(!interaction.observe(input(clicks: 8), now: 3, canScan: true),
                     "A click or Shift press during the scan must not retry")
        precondition(!interaction.observe(input(clicks: 8, shift: true), now: 4, canScan: true))
        precondition(interaction.observe(input(clicks: 8), now: 4.1, canScan: true),
                     "A second Shift tap after a scan can retry on the same lock")
        interaction.resetGesture(after: input(clicks: 8))
        precondition(!interaction.observe(input(clicks: 9), now: 5, canScan: false))
        precondition(interaction.observe(input(clicks: 9), now: 6, canScan: true),
                     "A fresh click can retry after the animation finishes")
        interaction.resetGesture(after: input(clicks: 9))
        precondition(interaction.observe(input(clicks: 10), now: 7, canScan: true),
                     "A further click can retry on the same lock")
        interaction.resetGesture(after: input(keys: 4, clicks: 10))
        precondition(!interaction.observe(input(keys: 4, clicks: 11), now: 8, canScan: true),
                     "Typing during the scan must block interactive retries")

        interaction = LockScreenInputTrigger(initial: input(shift: true))
        precondition(!interaction.observe(input(), now: 1, canScan: true), "A key held across locking does not count")
        precondition(!interaction.observe(input(shift: true), now: 2, canScan: true))
        precondition(!interaction.observe(input(keys: 4), now: 2.1, canScan: true), "Shift used to type takes the password path")
        precondition(!interaction.observe(input(keys: 4, clicks: 8), now: 3, canScan: true), "A later click may submit typed input")

        interaction = LockScreenInputTrigger(initial: input())
        precondition(!interaction.observe(input(clicks: 8), now: 1, canScan: false))
        precondition(interaction.observe(input(clicks: 8), now: 1.5, canScan: true), "A click can wake the display before starting a scan")
        interaction = LockScreenInputTrigger(initial: input())
        precondition(!interaction.observe(input(clicks: 8), now: 1, canScan: false))
        precondition(!interaction.observe(input(clicks: 8), now: 4, canScan: true), "Discard a stale wake click")
        precondition(interaction.observe(input(clicks: 9), now: 5, canScan: true), "An expired gesture does not block a fresh one")
        interaction = LockScreenInputTrigger(initial: input())
        precondition(!interaction.observe(input(clicks: 8), now: 1, canScan: false))
        precondition(!interaction.observe(input(keys: 4, clicks: 8), now: 1.5, canScan: true), "Typing cancels a pending click")

        precondition(LockScreenShortcut(modifiers: []) == nil)
        precondition(LockScreenShortcut(modifiers: .maskCommand)?.keyTitles == ["⌘"])
        let controlShift = LockScreenShortcut(modifiers: [.maskControl, .maskShift])!
        precondition(controlShift.keyTitles == ["CTRL", "⇧"])
        let encoded = try! JSONEncoder().encode(controlShift)
        precondition((try! JSONDecoder().decode(LockScreenShortcut.self, from: encoded)) == controlShift)
        let oldShortcut = Data("{\"modifierBits\":\(controlShift.modifiers.rawValue),\"keyCode\":40,\"keyLabel\":\"k\"}".utf8)
        let decoded = try? JSONDecoder().decode(LockScreenShortcut.self, from: oldShortcut)
        precondition(decoded == nil, "An unsupported saved key must fall back to Shift, never silently change its meaning")

        let modifierChord = LockScreenShortcut(modifiers: [.maskControl, .maskAlternate])!
        interaction = LockScreenInputTrigger(initial: input(), shortcut: modifierChord)
        precondition(!interaction.observe(input(modifiers: [.maskControl, .maskAlternate, .maskCommand]), now: 1, canScan: true))
        precondition(!interaction.observe(input(modifiers: modifierChord.modifiers), now: 2, canScan: true))
        precondition(!interaction.observe(input(), now: 3, canScan: true), "Releasing an unrelated chord cannot trigger a scan")
        precondition(!interaction.observe(input(modifiers: modifierChord.modifiers), now: 4, canScan: true))
        precondition(interaction.observe(input(), now: 5, canScan: true), "A modifier-only chord triggers on release")
        interaction.resetGesture(after: input())
        precondition(!interaction.observe(input(modifiers: modifierChord.modifiers), now: 6, canScan: true))
        precondition(interaction.observe(input(), now: 7, canScan: true), "The recorded chord can retry")
        interaction.resetGesture(after: input())
        precondition(interaction.observe(input(clicks: 8), now: 8, canScan: true), "A click can also retry after a shortcut")

        let external = FusionDisplay(id: "EXTERNAL", isBuiltIn: false, position: CGPoint(x: 1920, y: 0))
        let internalPanel = FusionDisplay(id: "INTERNAL", isBuiltIn: true, position: .zero)
        let screens = [external, internalPanel]
        precondition(FusionDisplay.selected(in: screens, preference: "auto") == internalPanel)
        precondition(FusionDisplay.selected(in: screens, preference: "primary") == external)
        precondition(FusionDisplay.selected(in: screens, preference: external.id) == external)
        precondition(FusionDisplay.selected(in: screens, preference: "DISCONNECTED") == internalPanel)
        precondition(FusionDisplay.selected(in: [external], preference: internalPanel.id) == external)
        precondition(FusionDisplay.selected(in: [], preference: "auto") == nil)
        let unidentified = FusionDisplay(id: "", isBuiltIn: false, position: .zero)
        precondition(FusionDisplay.choices(in: [internalPanel]) == [internalPanel])
        precondition(FusionDisplay.choices(in: [external, internalPanel, external, unidentified]) == [internalPanel, external],
                     "The visual picker must follow display positions and list each identifiable screen once")
        let left = FusionDisplay(id: "LEFT", isBuiltIn: false, position: CGPoint(x: -1920, y: 0))
        let above = FusionDisplay(id: "ABOVE", isBuiltIn: false, position: CGPoint(x: 0, y: 1080))
        let farRight = FusionDisplay(id: "FAR_RIGHT", isBuiltIn: false, position: CGPoint(x: 3840, y: 0))
        let five = [external, farRight, internalPanel, above, left]
        precondition(FusionDisplay.choices(in: five) == [left, above, internalPanel, external, farRight],
                     "All five displays should appear once, ordered by position")
        precondition(FusionDisplay.selected(in: five, preference: farRight.id) == farRight)
        precondition(FusionDisplay.selected(in: five.filter { $0 != farRight }, preference: farRight.id) == internalPanel,
                     "When the selected external display disconnects, use the built-in display")
        var hover = FusionHoverState()
        hover.reset(pointerInside: true)
        precondition(!hover.enter(), "A pointer already over the control must leave before it arms")
        hover.exit()
        precondition(hover.enter() && !hover.enter(), "Each entry can arm only one dwell")
        hover.exit()
        precondition(hover.enter(), "A new entry after leaving can retry")
        print("OK: explicit scan triggers, stale results and Fusion display selection")
    }
}
