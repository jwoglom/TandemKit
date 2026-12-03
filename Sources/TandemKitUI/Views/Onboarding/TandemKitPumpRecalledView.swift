import LoopKitUI
import SwiftUI

/// Offers no way on: a recalled pump is not to be used.
struct TandemKitPumpRecalledView: View {
    @Environment(\.dismissAction) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.guidanceColors) private var guidanceColors

    var body: some View {
        VStack(alignment: .leading) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Spacer()
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 48, weight: .semibold))
                                .foregroundColor(guidanceColors.critical)
                                .accessibilityHidden(true)
                            Spacer()
                        }
                        Text(
                            "This pump is affected by a FDA Class 1 Device Recall.",
                            comment: "Heading of the setup step shown for a pump on the FDA recall list"
                        )
                        .font(.headline)
                        Text(
                            "This pump's serial number is included in a list of devices which need immediate replacement and should not be used.",
                            comment: "Body of the setup step shown for a pump on the FDA recall list"
                        )
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                }
            }

            ContinueButton(
                text: Text(String(
                    localized: "View Next Steps",
                    comment: "Button on the recalled pump setup step that opens the FDA's recall notice"
                ))
            ) {
                openURL(RecalledPumpSerials.nextStepsURL)
            }
            .padding(.horizontal)
        }
        .edgesIgnoringSafeArea(.bottom)
        .navigationBarHidden(false)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(String(localized: "Cancel", comment: "Cancel button title"), action: {
                    self.dismiss()
                })
            }
        }
    }
}

#Preview {
    TandemKitPumpRecalledView()
}
