import Combine
import Foundation
@testable import TandemKit
import XCTest

/// Covers the fill cannula wizard's suspend step and its memory of the prime amount.
///
/// Most users prime the same amount at every site change, so the wizard pre-fills the amount used
/// for the last *successful* fill, persisted in `TandemPumpManagerState.lastCannulaFillAmount`.
@available(macOS 13.0, iOS 14.0, *) final class TandemKitFillCannulaViewModelTests: XCTestCase {
    private typealias ViewModel = TandemKitFillCannulaViewModel

    private var bluetooth: StubPumpBluetooth!
    private var manager: TandemPumpManager!

    override func setUp() {
        super.setUp()
        bluetooth = StubPumpBluetooth()
        manager = TandemPumpManager(state: TandemPumpManagerState(rawValue: [:]), bluetooth: bluetooth)
    }

    override func tearDown() {
        manager = nil
        bluetooth = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeViewModel() -> ViewModel {
        let viewModel = ViewModel(pumpManager: manager, done: {})
        viewModel.isSuspended = true
        viewModel.currentStep = .enterAmount
        return viewModel
    }

    /// Lets the view model's `DispatchQueue.main.async` hops run. The stub answers writes inline, so
    /// the only thing outstanding is the main-queue scheduling.
    private func drainMainQueue(iterations: Int = 20) {
        for _ in 0 ..< iterations {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
    }

    /// Runs a fill through to the pump's completion message.
    private func completeFill(_ viewModel: ViewModel) {
        bluetooth.stub(FillCannulaRequest.self, with: FillCannulaResponse(status: 0))
        viewModel.fillCannula()
        drainMainQueue()
        manager.fillCannulaStateStream.send(
            FillCannulaStateStreamResponse(stateId: FillCannulaStateStreamResponse.FillCannulaState.cannulaFilled.rawValue)
        )
        drainMainQueue()
    }

    // MARK: - Prefill

    func testTheFirstFillOffersTheDefaultAmount() {
        XCTAssertNil(manager.state.lastCannulaFillAmount)
        XCTAssertEqual(makeViewModel().primeAmount, ViewModel.defaultPrimeAmount, accuracy: 0.0001)
    }

    func testThePrefilledAmountAlwaysMatchesAnOfferedAmount() {
        // The picker tags its rows with `primeAmountOptions`, and shows no selection for a value
        // that is merely close to one, so both the default and a remembered amount have to snap.
        XCTAssertTrue(ViewModel.primeAmountOptions.contains(makeViewModel().primeAmount))

        manager.state.lastCannulaFillAmount = 0.7
        XCTAssertTrue(ViewModel.primeAmountOptions.contains(makeViewModel().primeAmount))
    }

    func testARememberedAmountIsPrefilled() {
        manager.state.lastCannulaFillAmount = 0.8

        XCTAssertEqual(makeViewModel().primeAmount, 0.8, accuracy: 0.0001)
    }

    func testTheOfferedAmountsAreThoseThePumpAccepts() {
        XCTAssertEqual(ViewModel.primeAmountOptions.first ?? 0, 0.1, accuracy: 0.0001)
        XCTAssertEqual(ViewModel.primeAmountOptions.last ?? 0, 1.0, accuracy: 0.0001)
    }

    func testARememberedAmountOverTheMaximumIsPrefilledAtTheMaximum() {
        // Saved by a build whose picker went up to 2 U.
        manager.state.lastCannulaFillAmount = 1.5

        XCTAssertEqual(makeViewModel().primeAmount, ViewModel.primeAmountOptions.last)
    }

    // MARK: - Recording

    func testACompletedFillRemembersItsAmount() {
        let viewModel = makeViewModel()
        viewModel.primeAmount = ViewModel.nearestPrimeAmount(to: 0.5)

        completeFill(viewModel)

        XCTAssertEqual(viewModel.currentStep, .done)
        XCTAssertEqual(manager.state.lastCannulaFillAmount ?? 0, 0.5, accuracy: 0.0001)
        // And the next run of the wizard opens on it.
        XCTAssertEqual(makeViewModel().primeAmount, 0.5, accuracy: 0.0001)
    }

    func testAFailedFillLeavesTheRememberedAmountAlone() {
        manager.state.lastCannulaFillAmount = 0.4

        let viewModel = makeViewModel()
        viewModel.primeAmount = ViewModel.nearestPrimeAmount(to: 0.9)
        // The pump refuses to start priming.
        bluetooth.stub(FillCannulaRequest.self, with: FillCannulaResponse(status: 1))
        viewModel.fillCannula()
        drainMainQueue()

        XCTAssertTrue(viewModel.failedFill)
        XCTAssertEqual(manager.state.lastCannulaFillAmount ?? 0, 0.4, accuracy: 0.0001)
    }

    // MARK: - Suspend

    private func stubBasalStatus(suspended: Bool) {
        bluetooth.stub(
            CurrentBasalStatusRequest.self,
            with: CurrentBasalStatusResponse(
                profileBasalRate: 800,
                currentBasalRate: suspended ? 0 : 800,
                basalModifiedBitmask: suspended ? 0x01 : 0x00
            )
        )
    }

    private func stubSuspendAnswer(status: Int) {
        bluetooth.stub(TempRateRequest.self, with: TempRateResponse(active: false, percentage: 0, startTimeRaw: 0, duration: 0))
        bluetooth.stub(SuspendPumpingRequest.self, with: SuspendPumpingResponse(status: status))
    }

    func testASuspendFromTheSuspendStepMovesOnToTheAmount() {
        stubBasalStatus(suspended: false)
        let viewModel = ViewModel(pumpManager: manager, done: {})
        viewModel.checkSuspendedStatus()
        drainMainQueue()
        XCTAssertEqual(viewModel.currentStep, .suspend)

        stubSuspendAnswer(status: 0)
        stubBasalStatus(suspended: true)
        viewModel.suspendPumping()
        drainMainQueue()

        XCTAssertEqual(viewModel.isSuspended, true)
        XCTAssertEqual(viewModel.currentStep, .enterAmount)
    }

    func testASuspendConfirmedAfterTheStatusCheckMovedOnDoesNotSkipTheFill() {
        // Already suspended: the pump refuses the suspend, and the driver reads it back as done.
        stubBasalStatus(suspended: true)
        stubSuspendAnswer(status: 1)
        let viewModel = ViewModel(pumpManager: manager, done: {})
        viewModel.checkSuspendedStatus()
        drainMainQueue()
        XCTAssertEqual(viewModel.currentStep, .enterAmount)

        viewModel.suspendPumping()
        drainMainQueue()

        XCTAssertFalse(viewModel.failedSuspend)
        XCTAssertEqual(viewModel.currentStep, .enterAmount)
    }

    func testAnUnansweredStatusCheckLeavesTheStatusUnknownUntilACheckIsAnswered() {
        let viewModel = ViewModel(pumpManager: manager, done: {})
        viewModel.checkSuspendedStatus()
        drainMainQueue()

        XCTAssertNil(viewModel.isSuspended)
        XCTAssertFalse(viewModel.isCheckingSuspendStatus)
        XCTAssertEqual(viewModel.currentStep, .suspend)

        stubBasalStatus(suspended: true)
        viewModel.checkSuspendedStatus()
        drainMainQueue()

        XCTAssertEqual(viewModel.isSuspended, true)
        XCTAssertEqual(viewModel.currentStep, .enterAmount)
    }
}
