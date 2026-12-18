import LoopKit
import LoopKitUI
import SwiftUI

struct TandemKitSetupView: View {
    @Environment(\.dismissAction) private var dismiss
    @Environment(\.guidanceColors) private var guidanceColors

    let nextAction: () -> Void
    /// Set when the host already holds the manager, which setup's Cancel leaves in place.
    var deleteAction: (() -> Void)?
    var pumpSaved = false

    @State private var showingDeleteConfirmation = false

    var body: some View {
        VStack(alignment: .leading) {
            List {
                Section(header: SectionHeader(label: String(
                    localized: "Ready to connect your Tandem Mobi?",
                    comment: "Subtitle for TandemKitSetupView"
                ))) {
                    HStack {
                        Spacer()
                        Image(imageName: "tandem_mobi")
                            .resizable()
                            .rotationEffect(.degrees(90))
                            .scaledToFit()
                            .padding(.horizontal)
                            .frame(height: 200)
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(
                            "In the first step you will configure your insulin type and pump settings.",
                            comment: "welcome to TandemKit1"
                        )
                        Text(
                            "Before getting started, make sure to have the charging pad available.",
                            comment: "welcome to TandemKit2"
                        )
                    }
                }
            }

            ContinueButton(action: nextAction)
                .padding(.horizontal)
        }
        .edgesIgnoringSafeArea(.bottom)
        .navigationBarHidden(false)
        .toolbar {
            ToolbarItem(placement: deleteAction == nil ? .navigationBarTrailing : .navigationBarLeading) {
                Button(String(localized: "Cancel", comment: "Cancel button title"), action: {
                    self.dismiss()
                })
            }
            if deleteAction != nil {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Text("Delete", comment: "Toolbar button on Tandem setup to delete a pump the app already holds")
                    }
                    .tint(guidanceColors.critical)
                }
            }
        }
        .confirmationAlert(isPresented: $showingDeleteConfirmation) {
            .removePump(appName: HostApp.current.appName, pumpSaved: pumpSaved) { deleteAction?() }
        }
    }
}

#Preview {
    TandemKitSetupView(nextAction: {})
}
