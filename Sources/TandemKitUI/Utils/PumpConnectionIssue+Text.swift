import Foundation

/// User-facing wording for each way the pump can be out of reach.
///
/// Every detail says what is still happening to their insulin: losing the connection stops the app
/// from reading or commanding the pump, but not the pump itself, which goes on delivering from its
/// own settings. That is the first thing someone reading a red banner needs to know.
extension PumpConnectionIssue {
    /// Short label, for the home-screen status highlight and as the banner heading.
    var title: String {
        switch self {
        case .bluetoothOff:
            return String(localized: "Bluetooth Off", comment: "Pump unreachable because the phone's Bluetooth is off")
        case .bluetoothUnauthorized:
            return String(
                localized: "Bluetooth Not Allowed",
                comment: "Pump unreachable because the app has no Bluetooth permission"
            )
        case .bluetoothUnavailable:
            return String(
                localized: "Bluetooth Unavailable",
                comment: "Pump unreachable because Bluetooth is otherwise unusable"
            )
        case .pumpUnreachable:
            return String(localized: "Pump Disconnected", comment: "title for pump disconnected notice")
        case .handshakeFailing:
            return String(
                localized: "Pump Pairing Problem",
                comment: "Pump keeps ending the secure connection while the app connects, so the app stopped retrying"
            )
        case .handedOff:
            return String(
                localized: "Pump Handed Off",
                comment: "This device handed the pump to another device, such as a watch, and is not connected to it"
            )
        case .pairedElsewhere:
            return String(
                localized: "Pair Pump Again",
                comment: "Another device paired with the pump after this one, so this device has to pair again to use it"
            )
        case .noRecentSync:
            return String(
                localized: "No Recent Pump Data",
                comment: "Pump link is nominally up but nothing has synced recently"
            )
        }
    }

    /// What it means and what to do, for the screens with room for a sentence or two. `lastSync` is
    /// the last time the app connected to the pump, which each detail gives when it is known.
    func detail(
        appName: String,
        lastKnownDelivery: LastKnownBasalDelivery? = nil,
        lastSync: Date? = nil,
        now: Date = Date()
    ) -> String {
        let since = lastSync.map { LastKnownBasalDelivery.timeText($0, now: now) }
        let ago = lastSync.map { LastKnownBasalDelivery.elapsedDescription(now.timeIntervalSince($0)) }

        switch self {
        case .bluetoothOff:
            guard let since, let ago else {
                return String(
                    format: String(
                        localized: "%@ cannot reach your pump while Bluetooth is off. Your pump keeps delivering insulin from its own settings. Turn Bluetooth on in your phone's Settings app.",
                        comment: "detail for the Bluetooth off notice"
                    ),
                    appName
                )
            }
            return String(
                format: String(
                    localized: "%1$@ cannot reach your pump while Bluetooth is off, and has not connected to it since %2$@ (%3$@). Your pump keeps delivering insulin from its own settings. Turn Bluetooth on in your phone's Settings app.",
                    comment: "detail for the Bluetooth off notice; the placeholders are the app's name, the time of the last connection and how long ago that was"
                ),
                appName,
                since,
                ago
            )
        case .bluetoothUnauthorized:
            guard let since, let ago else {
                return String(
                    format: String(
                        localized: "%@ does not have permission to use Bluetooth, so it cannot reach your pump. Your pump keeps delivering insulin from its own settings. Allow Bluetooth for the app in your phone's Settings app.",
                        comment: "detail for the Bluetooth permission notice"
                    ),
                    appName
                )
            }
            return String(
                format: String(
                    localized: "%1$@ does not have permission to use Bluetooth, so it cannot reach your pump and has not connected to it since %2$@ (%3$@). Your pump keeps delivering insulin from its own settings. Allow Bluetooth for the app in your phone's Settings app.",
                    comment: "detail for the Bluetooth permission notice; the placeholders are the app's name, the time of the last connection and how long ago that was"
                ),
                appName,
                since,
                ago
            )
        case .bluetoothUnavailable:
            guard let since, let ago else {
                return String(
                    localized: "Your phone's Bluetooth is not usable right now, so your pump cannot be reached. Your pump keeps delivering insulin from its own settings.",
                    comment: "detail for the Bluetooth unavailable notice"
                )
            }
            return String(
                format: String(
                    localized: "Your phone's Bluetooth is not usable right now, so your pump cannot be reached and has not connected since %1$@ (%2$@). Your pump keeps delivering insulin from its own settings.",
                    comment: "detail for the Bluetooth unavailable notice; the placeholders are the time of the last connection and how long ago that was"
                ),
                since,
                ago
            )
        case .pumpUnreachable:
            if let lastKnownDelivery {
                return lastKnownDelivery.localizedDescription(appName: appName, now: now)
            }
            guard let since, let ago else {
                return String(
                    format: String(
                        localized: "%@ is not connected to your pump, so it cannot read from it or send it anything. Your pump keeps delivering insulin from its own settings. Keep the pump nearby and powered on — reconnection is automatic.",
                        comment: "detail for the pump disconnected notice"
                    ),
                    appName
                )
            }
            return String(
                format: String(
                    localized: "%1$@ has not connected to your pump since %2$@ (%3$@), so it cannot read from it or send it anything. Your pump keeps delivering insulin from its own settings. Keep the pump nearby and powered on — reconnection is automatic.",
                    comment: "detail for the pump disconnected notice; the placeholders are the app's name, the time of the last connection and how long ago that was"
                ),
                appName,
                since,
                ago
            )
        case .handshakeFailing:
            guard let since, let ago else {
                return String(
                    format: String(
                        localized: "Your pump is rejecting connections from this device. This may be caused by a Bluetooth connection problem, pairing the pump to a different device, or running multiple apps that control the pump on the same device. Please disconnect the pump from all apps and re-pair to resume %@ controlling insulin delivery. Your pump's profile settings are used until this is resolved.",
                        comment: "detail for the pump pairing problem notice; the placeholder is the app's name"
                    ),
                    appName
                )
            }
            return String(
                format: String(
                    localized: "Your pump is rejecting connections from this device since %1$@ (%2$@). This may be caused by a Bluetooth connection problem, pairing the pump to a different device, or running multiple apps that control the pump on the same device. Please disconnect the pump from all apps and re-pair to resume %3$@ controlling insulin delivery. Your pump's profile settings are used until this is resolved.",
                    comment: "detail for the pump pairing problem notice; the placeholders are the time of the last connection, how long ago that was, and the app's name"
                ),
                since,
                ago,
                appName
            )
        case .handedOff:
            return String(
                format: String(
                    localized: "%@ on this device has handed your pump to another device and is not sending it anything. Your pump keeps delivering insulin, as that device directs it or from its own settings. To use the pump from this device again, take it back in the pump's settings here.",
                    comment: "detail for the pump handed off notice; the placeholder is the app's name"
                ),
                appName
            )
        case .pairedElsewhere:
            return String(
                format: String(
                    localized: "Your pump is paired with another device, so %@ on this device cannot read from it or send it anything. Your pump keeps delivering insulin, as that device directs it or from its own settings. To use the pump from this device again, pair it again in the pump's settings here with the pump's 6-digit code.",
                    comment: "detail for the pump paired elsewhere notice; the placeholder is the app's name"
                ),
                appName
            )
        case .noRecentSync:
            guard let since, let ago else {
                return String(
                    format: String(
                        localized: "Your pump has not sent %@ an update recently, so the values shown may be out of date. Your pump keeps delivering insulin from its own settings.",
                        comment: "detail for the stale pump data notice"
                    ),
                    appName
                )
            }
            return String(
                format: String(
                    localized: "Your pump has not sent %1$@ an update since %2$@ (%3$@), so the values shown may be out of date. Your pump keeps delivering insulin from its own settings.",
                    comment: "detail for the stale pump data notice; the placeholders are the app's name, the time of the last update and how long ago that was"
                ),
                appName,
                since,
                ago
            )
        }
    }

    /// SF Symbol for the home-screen status highlight.
    var imageName: String {
        switch self {
        case .bluetoothOff, .bluetoothUnauthorized, .bluetoothUnavailable, .handshakeFailing:
            return "exclamationmark.circle.fill"
        case .pumpUnreachable, .noRecentSync:
            return "antenna.radiowaves.left.and.right.slash"
        case .handedOff, .pairedElsewhere:
            return "applewatch.radiowaves.left.and.right"
        }
    }
}
