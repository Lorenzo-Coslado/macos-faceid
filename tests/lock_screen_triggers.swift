import Foundation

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
