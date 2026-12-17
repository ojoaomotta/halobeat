import Foundation
import IOKit.pwr_mgt

/// Prevents macOS display sleep while music is playing when "Keep screen awake" is enabled.
@MainActor
final class SleepAssertionManager {
    static let shared = SleepAssertionManager()

    private var assertionID: IOPMAssertionID = 0
    private var isHoldingAssertion = false

    private init() {}

    func update(shouldKeepAwake: Bool) {
        if shouldKeepAwake && !isHoldingAssertion {
            let reason = "Lumn is keeping your display awake while music is playing" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertionID
            )
            if result == kIOReturnSuccess {
                isHoldingAssertion = true
            }
        } else if !shouldKeepAwake && isHoldingAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isHoldingAssertion = false
        }
    }
}
