import Foundation
@testable import TandemKit
import XCTest

@available(macOS 13.0, iOS 14.0, *) final class TandemKitHandoffViewModelTests: XCTestCase {
    private var bluetooth: StubPumpBluetooth!
    private var manager: TandemPumpManager!

    override func setUp() {
        super.setUp()
        bluetooth = StubPumpBluetooth()
        var state = TandemPumpManagerState(rawValue: [:])
        state.pumpState.derivedSecret = Data(repeating: 7, count: 32)
        manager = TandemPumpManager(state: state, bluetooth: bluetooth)
    }

    override func tearDown() {
        manager = nil
        bluetooth = nil
        super.tearDown()
    }

    func testHandingOffReleasesThePumpAndShowsIt() {
        let viewModel = TandemKitHandoffViewModel(pumpManager: manager, openPairing: {})

        viewModel.handOff()

        XCTAssertTrue(manager.isControlReleased)
        XCTAssertTrue(viewModel.handoff.isReleased)
    }

    func testTakingBackWithTheKeyHeldShowsTheReconnect() {
        let viewModel = TandemKitHandoffViewModel(pumpManager: manager, openPairing: {})
        viewModel.handOff()

        viewModel.takeBack()

        XCTAssertEqual(viewModel.handoff, manager.state.controlHandoff)
        XCTAssertFalse(viewModel.handoff.isReleased)
    }

    func testPairingAgainOpensThePairingScreen() {
        var opened = 0
        let viewModel = TandemKitHandoffViewModel(pumpManager: manager, openPairing: { opened += 1 })

        viewModel.pairAgain()

        XCTAssertEqual(opened, 1)
    }
}
