import SwiftUI

struct TandemKitHandoffView: View {
    @StateObject var viewModel: TandemKitHandoffViewModel

    @State private var showingHandOffConfirmation = false

    var body: some View {
        List {
            switch viewModel.handoff {
            case .holding:
                holdingSections
            case let .released(at):
                releasedSections(since: at)
            case .taking:
                takingSections
            case .needsPairing:
                needsPairingSections
            }

            Section {
                Text(
                    "Experimental, and not tested on a pump. This is not medical advice. Talk with your care team about how you manage your diabetes.",
                    comment: "Caveat at the foot of the pump hand-off screen"
                )
                .font(.footnote)
                .foregroundColor(.secondary)
            }
        }
        .alert(
            String(localized: "Hand Off Pump?", comment: "Title of the confirmation before handing the pump to another device"),
            isPresented: $showingHandOffConfirmation
        ) {
            Button(String(localized: "Cancel", comment: "Cancel button title"), role: .cancel) {}
            Button(String(localized: "Hand Off", comment: "Button that confirms handing the pump to another device")) {
                viewModel.handOff()
            }
        } message: {
            Text(String(
                format: String(
                    localized: "%@ on this device will stop reading from your pump and sending it anything until you take the pump back here. Your pump keeps delivering insulin.",
                    comment: "Message of the confirmation before handing the pump to another device (1: the app's name)"
                ),
                viewModel.appName
            ))
        }
    }

    @ViewBuilder private var holdingSections: some View {
        Section {
            Text(String(
                format: String(
                    localized: "Handing off lets another device, such as a watch, take over your pump from %@ on this device.",
                    comment: "First paragraph of the pump hand-off screen (1: the app's name)"
                ),
                viewModel.appName
            ))
            Text(
                "Your pump pairs with one device at a time. The other device pairs with the pump's 6-digit code, and this device then stops sending the pump anything until you take the pump back here, which needs the code again.",
                comment: "Second paragraph of the pump hand-off screen"
            )
            Text(
                "Your pump keeps delivering insulin throughout. A bolus or temporary basal rate that is already running carries on.",
                comment: "Third paragraph of the pump hand-off screen"
            )
        }
        Section {
            Button(String(localized: "Hand Off Pump", comment: "Button that hands the pump to another device")) {
                showingHandOffConfirmation = true
            }
            .accessibilityIdentifier("handoff_release")
        }
    }

    @ViewBuilder private func releasedSections(since date: Date) -> some View {
        Section {
            Text(String(
                format: String(
                    localized: "Pump handed off at %@.",
                    comment: "Status on the pump hand-off screen while the pump is handed off (1: the time of day it was handed off)"
                ),
                TandemKitHandoffViewModel.sinceText(date)
            ))
            .accessibilityIdentifier("handoff_status_released")
            Text(
                "This device is not connected to your pump. Your pump keeps delivering insulin, as the other device directs it or from its own settings.",
                comment: "Explanation on the pump hand-off screen while the pump is handed off"
            )
        }
        Section(footer: Text(
            "If no other device has paired with the pump since, it reconnects on its own. Otherwise you will be asked to pair again with the pump's 6-digit code.",
            comment: "Footer under the button that takes the pump back"
        )) {
            Button(String(localized: "Take Back Pump", comment: "Button that takes the pump back from another device")) {
                viewModel.takeBack()
            }
            .accessibilityIdentifier("handoff_take")
        }
    }

    @ViewBuilder private var takingSections: some View {
        Section {
            HStack {
                ProgressView()
                Text("Reconnecting to your pump…", comment: "Status on the pump hand-off screen while this device reconnects to the pump")
                    .padding(.leading, 8)
            }
            .accessibilityIdentifier("handoff_status_taking")
        }
        // A pump still connected to the other device refuses the connect, which reads as out of range.
        Section(footer: Text(
            "If another device paired with the pump, this device cannot reconnect until you pair again with the pump's 6-digit code.",
            comment: "Footer under the button that pairs again while this device is reconnecting to the pump"
        )) {
            pairAgainButton
        }
    }

    private var pairAgainButton: some View {
        Button(String(localized: "Pair Pump Again", comment: "Button that starts pairing to take the pump back")) {
            viewModel.pairAgain()
        }
        .accessibilityIdentifier("handoff_pair")
    }

    @ViewBuilder private var needsPairingSections: some View {
        Section {
            Text(
                "Your pump is paired with another device.",
                comment: "Status on the pump hand-off screen when another device paired with the pump"
            )
            .accessibilityIdentifier("handoff_status_needs_pairing")
            Text(
                "To use the pump from this device again, pair it again with the pump's 6-digit code. Your pump keeps delivering insulin meanwhile, as the other device directed it or from its own settings.",
                comment: "Explanation on the pump hand-off screen when another device paired with the pump"
            )
        }
        Section {
            pairAgainButton
        }
    }
}
