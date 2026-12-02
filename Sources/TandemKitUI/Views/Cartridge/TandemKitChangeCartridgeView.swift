import LoopKitUI
import SwiftUI

struct TandemKitChangeCartridgeView: View {
    @Environment(\.guidanceColors) private var guidanceColors
    @StateObject var viewModel: TandemKitChangeCartridgeViewModel

    @State private var didLoad = false
    @State private var actionSheet: CartridgeActionSheet?
    @State private var isConfirmingChangeCartridge = false

    var body: some View {
        WizardStepContainer(
            currentStep: viewModel.currentStep.rawValue + 1,
            totalSteps: 6,
            canCancel: !viewModel.isProcessing,
            disableInteractiveDismiss: true,
            lockModalWhenCantCancel: true,
            onCancel: handleCancel
        ) {
            currentStepView
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing),
                    removal: .move(edge: .leading)
                ))
                .id(viewModel.currentStep)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: WizardLayout.verticalPadding) {
                bottomWarnings
                bottomActionView
            }
            .wizardHorizontalPadding()
            .padding(.vertical, WizardLayout.verticalPadding)
        }
        .confirmationAlert(item: $actionSheet) { sheet in
            switch sheet {
            case .cancel: return cancelOperationSheet
            case .suspend: return suspendInsulinSheet
            case .recoverStuckMode: return recoverStuckModeSheet
            }
        }
        .onChange(of: viewModel.stuckModeRecoveryOffered) { offered in
            guard offered else { return }
            viewModel.stuckModeRecoveryOffered = false
            actionSheet = .recoverStuckMode
        }
        .alert(
            String(localized: "Change Cartridge", comment: "Title for the change cartridge disconnect confirmation alert"),
            isPresented: $isConfirmingChangeCartridge
        ) {
            Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) { }
            Button(String(localized: "Begin Cartridge Change", comment: "Confirm button to begin the cartridge change")) {
                viewModel.enterChangeCartridgeMode()
            }
        } message: {
            Text(
                "Has the pump been removed from your body?",
                comment: "Change cartridge safety confirmation asking the user to confirm the pump is removed from their body"
            )
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            viewModel.checkSuspendedStatus()
        }
    }

    @ViewBuilder private var currentStepView: some View {
        switch viewModel.currentStep {
        case .suspend:
            suspendStepContent
        case .enterMode:
            enterModeStepContent
        case .waitingForReady:
            waitingForReadyStepContent
        case .physicalChange:
            physicalChangeStepContent
        case .completing:
            completingStepContent
        case .done:
            doneStepContent
        }
    }

    @ViewBuilder private var bottomWarnings: some View {
        switch viewModel.currentStep {
        case .suspend:
            if !viewModel.isCheckingSuspendStatus {
                WizardWarning(text: String(
                    localized: "Changing your cartridge will require suspending insulin delivery.",
                    comment: "Warning message for cartridge change"
                ))
            }
        case .enterMode:
            if viewModel.hasActiveNotifications {
                WizardWarning(text: String(
                    localized: "Dismiss all notifications before starting cartridge change",
                    comment: "Warning message"
                ))
            }
            if viewModel.indeterminateEnterMode {
                WizardWarning(text: String(
                    localized: """
                    The pump did not respond, so it is unclear whether it started the cartridge change. \
                    Cancel to take the pump back out of cartridge change mode, then start again.
                    """,
                    comment: "Error message shown when the pump did not answer the change cartridge request"
                ))
            }
        case .physicalChange:
            if viewModel.hasActiveNotifications {
                WizardWarning(text: String(
                    localized: "Dismiss all notifications before continuing",
                    comment: "Warning message"
                ))
            }
        case .waitingForReady, .completing, .done:
            EmptyView()
        }
    }

    @ViewBuilder private var bottomActionView: some View {
        switch viewModel.currentStep {
        case .suspend:
            if viewModel.isSuspended == true {
                ContinueButton(text: Text("Continue", comment: "Continue button")) {
                    withAnimation {
                        viewModel.currentStep = viewModel.currentStep.nextStep() ?? .done
                    }
                }
            } else if viewModel.isSuspended == nil, !viewModel.isCheckingSuspendStatus {
                ContinueButton(text: Text("Try Again", comment: "Retry button")) {
                    viewModel.checkSuspendedStatus()
                }
            } else {
                ContinueButton(
                    text: Text("Suspend insulin delivery", comment: "Button to suspend"),
                    loading: $viewModel.loadingSuspend,
                    disabled: Binding(
                        get: { viewModel.isSuspended == nil },
                        set: { _ in }
                    )
                ) {
                    actionSheet = .suspend
                }
            }
        case .enterMode:
            ContinueButton(
                text: Text("Start cartridge change", comment: "Button text"),
                loading: $viewModel.loadingEnterMode,
                disabled: Binding(
                    get: { !viewModel.canStartChange },
                    set: { _ in }
                )
            ) {
                isConfirmingChangeCartridge = true
            }
        case .waitingForReady:
            EmptyView()
        case .physicalChange:
            Button(action: {
                viewModel.cartridgeInserted()
            }) {
                Text("New Cartridge Inserted", comment: "Button text")
            }
            .disabled(viewModel.hasActiveNotifications)
            .buttonStyle(ActionButtonStyle())
        case .completing:
            if viewModel.failedExitMode {
                ContinueButton(
                    text: Text("Retry", comment: "Retry button"),
                    loading: $viewModel.loadingExitMode
                ) {
                    viewModel.retryExitCartridgeMode()
                }
            } else {
                EmptyView()
            }
        case .done:
            VStack {
                Button(action: { viewModel.toFillTubing() }) {
                    Text("Fill Tubing", comment: "Button text")
                }
                .buttonStyle(ActionButtonStyle())

                Button(action: { viewModel.done() }) {
                    Text("Done", comment: "Button text")
                }
                .buttonStyle(ActionButtonStyle(.secondary))
            }
        }
    }

    // MARK: - Step Content Views

    private var suspendStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Step header
            VStack(alignment: .leading, spacing: 8) {
                Text("Suspend Insulin", comment: "Step header")
                    .font(.title2)
                    .fontWeight(.bold)
                Text("Insulin delivery will be suspended during the cartridge change.", comment: "Step description")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            // Step content
            if viewModel.isCheckingSuspendStatus {
                HStack(spacing: 12) {
                    ActivityIndicator(isAnimating: .constant(true), style: .medium)
                    Text("Checking insulin delivery status...", comment: "Status text")
                        .font(.headline)
                }
                .wizardCard(background: Color.blue.opacity(0.1))
            } else if viewModel.isSuspended == true {
                Label(
                    String(localized: "Insulin suspended", comment: "Status text"),
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundColor(.green)
                .font(.headline)
                .wizardCard(background: Color.green.opacity(0.1))
            } else {
                if viewModel.failedSuspend {
                    Label(
                        String(localized: "Failed to suspend insulin. Please try again.", comment: "Error message"),
                        systemImage: "exclamationmark.circle.fill"
                    )
                    .foregroundColor(guidanceColors.critical)
                    .wizardCard(background: guidanceColors.critical.opacity(0.1))
                }
                if viewModel.isSuspended == nil, !viewModel.isCheckingSuspendStatus {
                    Label(
                        String(
                            localized: "Could not read whether insulin delivery is suspended. Keep the pump near your phone and try again.",
                            comment: "Error message when the pump did not answer the insulin delivery status check"
                        ),
                        systemImage: "exclamationmark.circle.fill"
                    )
                    .foregroundColor(guidanceColors.critical)
                    .wizardCard(background: guidanceColors.critical.opacity(0.1))
                }
            }
        }
    }

    private var enterModeStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Disconnect Pump", comment: "Step header")
                    .font(.title2)
                    .fontWeight(.bold)
                Text(
                    viewModel.hasActiveNotifications
                        ? dismissNotificationsText
                        : String(localized: "Disconnect before changing the cartridge.", comment: "Step description")
                )
                .font(.subheadline)
                .foregroundColor(.secondary)
            }

            if viewModel.hasActiveNotifications {
                WizardNotificationsPanel(viewModel: viewModel.notificationsViewModel)
            } else if viewModel.showsGraphics {
                WizardGraphic(graphic: .disconnectInfusionSet)
            }

            if viewModel.failedEnterMode {
                Label(
                    String(
                        localized:
                        "Failed to enter change mode. Ensure insulin delivery is suspended and check pump notifications.",
                        comment: "Error message"
                    ),
                    systemImage: "exclamationmark.circle.fill"
                )
                .foregroundColor(guidanceColors.critical)
                .wizardCard(background: guidanceColors.critical.opacity(0.1))
            }
        }
        .task {
            viewModel.checkNotificationsBeforeChange()
        }
    }

    private var dismissNotificationsText: String {
        String(
            localized: "Please dismiss the active notifications on your pump before changing the cartridge.",
            comment: "Step description shown while the pump has notifications to dismiss"
        )
    }

    private var waitingForReadyStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Waiting for Pump", comment: "Step header")
                    .font(.title2)
                    .fontWeight(.bold)
                Text(
                    "The pump is preparing to change the cartridge. Do not remove the cartridge.",
                    comment: "Step description"
                )
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            if viewModel.changeCartridgeState == .readyToChange {
                Label(
                    String(localized: "Pump is ready", comment: "Status text"),
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundColor(.green)
                .font(.headline)
                .wizardCard(background: Color.green.opacity(0.1))
            } else {
                HStack(spacing: 12) {
                    ActivityIndicator(isAnimating: .constant(true), style: .medium)
                    Text("Preparing pump...", comment: "Status text")
                        .font(.headline)
                }
                .wizardCard(background: Color.blue.opacity(0.1))
            }
        }
    }

    private var physicalChangeStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Replace Cartridge", comment: "Step header")
                    .font(.title2)
                    .fontWeight(.bold)
                if viewModel.hasActiveNotifications {
                    Text(dismissNotificationsText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }

            if viewModel.hasActiveNotifications {
                WizardNotificationsPanel(viewModel: viewModel.notificationsViewModel)
            } else {
                if viewModel.showsGraphics {
                    WizardGraphic(graphic: .replaceCartridge)
                }
                replaceCartridgeInstructions
            }
        }
        .task {
            await viewModel.startPeriodicNotificationCheck()
        }
        .onDisappear {
            viewModel.stopPeriodicNotificationCheck()
        }
    }

    private var replaceCartridgeInstructions: some View {
        VStack(alignment: .leading, spacing: 12) {
            instructionRow(number: 1, text: String(
                localized:
                "Ensure the infusion set is disconnected from your body.",
                comment: "Instruction"
            ))
            instructionRow(number: 2, text: String(
                localized:
                "Remove the old cartridge from the pump by twisting it off",
                comment: "Instruction"
            ))
            instructionRow(number: 3, text: String(
                localized:
                "Insert a new cartridge and ensure it is securely in place",
                comment: "Instruction"
            ))
            instructionRow(number: 4, text: String(
                localized:
                "Press the button below when complete",
                comment: "Instruction"
            ))
        }
        .wizardCard(background: Color(.secondarySystemGroupedBackground))
    }

    private var completingStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !viewModel.failedExitMode {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Waiting for Pump", comment: "Step header")
                        .font(.title2)
                        .fontWeight(.bold)
                    Text(
                        "The pump is completing the cartridge change. Do not remove the cartridge.",
                        comment: "Step description"
                    )
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                }
            }

            if viewModel.loadingExitMode {
                HStack(spacing: 12) {
                    ActivityIndicator(isAnimating: .constant(true), style: .medium)
                    Text("Completing cartridge change...", comment: "Status text")
                        .font(.headline)
                }
                .wizardCard(background: Color.blue.opacity(0.1))
            }

            if viewModel.failedExitMode {
                Label(
                    String(localized: "Failed to complete cartridge change. Please try again.", comment: "Error message"),
                    systemImage: "exclamationmark.circle.fill"
                )
                .foregroundColor(guidanceColors.critical)
                .wizardCard(background: guidanceColors.critical.opacity(0.1))
            }
        }
    }

    private var doneStepContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 20) {
                if viewModel.foundCartridgeAlreadyLoaded {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(guidanceColors.warning)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.green)
                }

                VStack(spacing: 8) {
                    if viewModel.foundCartridgeAlreadyLoaded {
                        Text("Cartridge already loaded", comment: "Title when the pump already has a cartridge loaded from an unfinished cartridge change")
                            .font(.title2)
                            .fontWeight(.bold)
                            .multilineTextAlignment(.center)

                        Text(
                            "The pump is not allowing the cartridge to be changed right now because a prior cartridge change was recently completed. You must fill the tubing with this cartridge before returning to replace the cartridge.",
                            comment: "Description when the pump already has a cartridge loaded from an unfinished cartridge change"
                        )
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    } else {
                        Text("Cartridge change complete!", comment: "Success message")
                            .font(.title2)
                            .fontWeight(.bold)
                            .multilineTextAlignment(.center)

                        Text("You can now fill your tubing and cannula", comment: "Success description")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        }
    }

    // MARK: - Helper Views

    private func instructionRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number).")
                .font(.headline)
                .foregroundColor(.blue)
            Text(text)
                .font(.body)
        }
    }

    // MARK: - Actions

    private func handleCancel() {
        if viewModel.currentStep == .suspend || viewModel.currentStep == .done {
            viewModel.done()
        } else {
            actionSheet = .cancel
        }
    }

    // MARK: - Confirmation Dialogs

    var suspendInsulinSheet: ConfirmationDialogContent {
        ConfirmationDialogContent(
            title: Text("Suspend insulin delivery?", comment: "Confirmation dialog title"),
            message: Text(
                "This will stop all insulin delivery until you resume.",
                comment: "Confirmation dialog message"
            ),
            actions: [
                .destructive(Text("Yes, Suspend Insulin", comment: "Confirm button")) {
                    viewModel.suspendPumping()
                },
                .cancel(Text("Cancel", comment: "Cancel button"))
            ]
        )
    }

    var recoverStuckModeSheet: ConfirmationDialogContent {
        ConfirmationDialogContent(
            title: Text("Failed to enter change cartridge mode.", comment: "Confirmation dialog title"),
            message: Text(
                """
                REMOVE THE PUMP FROM YOUR BODY NOW.

                If you started a cartridge change and didn't complete it, the pump may still be in that mode. \
                Press OK to attempt to stop the cartridge change operation and then try again.
                """,
                comment: "Confirmation dialog message shown when the pump refuses to enter cartridge change mode"
            ),
            actions: [
                .standard(Text("OK", comment: "OK button")) {
                    viewModel.recoverFromStuckMode()
                },
                .cancel(Text("Cancel", comment: "Cancel button"))
            ]
        )
    }

    var cancelOperationSheet: ConfirmationDialogContent {
        ConfirmationDialogContent(
            title: Text("Cancel cartridge change?", comment: "Confirmation dialog title"),
            message: Text(
                "The cartridge change is not complete. The pump will attempt to exit change mode.",
                comment: "Confirmation dialog message"
            ),
            actions: [
                .destructive(Text("Yes, Cancel", comment: "Confirm button")) {
                    viewModel.cancelOperation()
                    viewModel.done()
                },
                .cancel(Text("No, Continue", comment: "Cancel button"))
            ]
        )
    }
}

enum CartridgeActionSheet: Identifiable {
    case cancel
    case suspend
    case recoverStuckMode
    var id: Self { self }
}

// MARK: - Preview Helpers

private extension TandemKitChangeCartridgeViewModel {
    static func preview(step: CartridgeChangeStep, configure: (TandemKitChangeCartridgeViewModel) -> Void = { _ in
    }) -> TandemKitChangeCartridgeViewModel {
        let viewModel = TandemKitChangeCartridgeViewModel(pumpManager: nil, done: {}, toFillTubing: {})
        viewModel.currentStep = step
        configure(viewModel)
        return viewModel
    }

    static var previewSuspendPrompt: TandemKitChangeCartridgeViewModel {
        preview(step: .suspend) {
            $0.isSuspended = false
        }
    }

    static var previewEnterMode: TandemKitChangeCartridgeViewModel {
        preview(step: .enterMode) {
            $0.isSuspended = true
        }
    }

    static var previewWaitingForReady: TandemKitChangeCartridgeViewModel {
        preview(step: .waitingForReady) {
            $0.isSuspended = true
            $0.isProcessing = true
            $0.changeCartridgeState = .readyToChange
        }
    }

    static var previewPhysicalChange: TandemKitChangeCartridgeViewModel {
        preview(step: .physicalChange) {
            $0.isSuspended = true
        }
    }

    static var previewCompleting: TandemKitChangeCartridgeViewModel {
        preview(step: .completing) {
            $0.isSuspended = true
            $0.isProcessing = true
            $0.loadingExitMode = true
        }
    }

    static var previewCompleted: TandemKitChangeCartridgeViewModel {
        preview(step: .done) {
            $0.isSuspended = true
            $0.isProcessing = false
        }
    }
}

#Preview("Step 1 – Suspend") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewSuspendPrompt)
    }
    .environment(\.guidanceColors, GuidanceColors())
}

#Preview("Step 2 – Enter Mode") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewEnterMode)
    }
    .environment(\.guidanceColors, GuidanceColors())
}

#Preview("Step 3 – Waiting") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewWaitingForReady)
    }
    .environment(\.guidanceColors, GuidanceColors())
}

#Preview("Step 4 – Physical Change") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewPhysicalChange)
    }
    .environment(\.guidanceColors, GuidanceColors())
}

#Preview("Step 5 – Completing") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewCompleting)
    }
    .environment(\.guidanceColors, GuidanceColors())
}

#Preview("Step 6 – Done") {
    NavigationView {
        TandemKitChangeCartridgeView(viewModel: .previewCompleted)
    }
    .environment(\.guidanceColors, GuidanceColors())
}
