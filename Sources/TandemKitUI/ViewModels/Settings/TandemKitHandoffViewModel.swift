import Combine
import Foundation
import LoopKit

final class TandemKitHandoffViewModel: ObservableObject {
    @Published private(set) var handoff: ControlHandoff
    @Published private(set) var isConnected: Bool

    private let pumpManager: TandemPumpManager
    private let openPairing: () -> Void
    private var refresh: AnyCancellable?

    var appName: String { HostApp.current.appName }

    init(pumpManager: TandemPumpManager, openPairing: @escaping () -> Void) {
        self.pumpManager = pumpManager
        self.openPairing = openPairing
        handoff = pumpManager.state.controlHandoff
        isConnected = pumpManager.state.isConnected
        // The release and a take both end on the driver's queues, with nothing published for this screen.
        refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.readState()
        }
    }

    private func readState() {
        let current = pumpManager.state.controlHandoff
        if current != handoff { handoff = current }
        let connected = pumpManager.state.isConnected
        if connected != isConnected { isConnected = connected }
    }

    func handOff() {
        pumpManager.releaseControl()
        readState()
    }

    func takeBack() {
        pumpManager.takeControl()
        readState()
    }

    func pairAgain() {
        openPairing()
    }

    static func sinceText(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }
}
