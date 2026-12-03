import Foundation
import LoopKit

extension TandemPumpManager {
    static let pumpRecallAlertIdentifier = "pump-recall"

    /// For a pump set up before setup checked the recall list, or before the list named it.
    func checkSavedPumpAgainstRecall(_ recalled: RecalledPumpSerials = .bundled) {
        guard let serial = state.pumpState.pumpSerial, recalled.contains(serial) else { return }
        logger.error("The saved pump's serial is on the FDA Class 1 recall list; alerting once the host attaches")
        isRecallAlertDue = true
    }

    /// The manager is restored before the host attaches, so the check's alert waits for it.
    func issueRecallAlertIfDue() {
        guard isRecallAlertDue else { return }
        isRecallAlertDue = false

        let content = LoopKit.Alert.Content(
            title: String(localized: "Pump Recalled", comment: "Title of the alert that the pump is on the FDA recall list"),
            body: [
                String(
                    localized: "This pump is affected by a FDA Class 1 Device Recall.",
                    comment: "First sentence of the alert that the pump is on the FDA recall list"
                ),
                String(
                    localized: "This pump's serial number is included in a list of devices which need immediate replacement and should not be used.",
                    comment: "Second sentence of the alert that the pump is on the FDA recall list"
                ),
            ].joined(separator: " "),
            acknowledgeActionButtonLabel: String(localized: "OK", comment: "Acknowledges the pump recall alert")
        )
        let alert = LoopKit.Alert(
            identifier: Self.alertIdentifier(Self.pumpRecallAlertIdentifier),
            foregroundContent: content,
            backgroundContent: content,
            trigger: .immediate,
            interruptionLevel: .timeSensitive
        )
        pumpDelegate.notify { delegate in
            guard let delegate else { return }
            Task { await delegate.issueAlert(alert) }
        }
    }
}
