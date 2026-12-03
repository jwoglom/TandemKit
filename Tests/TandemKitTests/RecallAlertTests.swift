import LoopKit
@testable import TandemKit
import XCTest

@available(macOS 13.0, iOS 14.0, *) final class RecallAlertTests: XCTestCase {
    private static let recalledSerial: UInt32 = 1_234_567
    private static let recallList = RecalledPumpSerials(tsv: "Serial Number\tModel\r\n\(recalledSerial)\tMobi\r\n")

    private var manager: TandemPumpManager!
    private var delegate: MockPumpManagerDelegate!
    private var delegateQueue: DispatchQueue!

    override func setUp() {
        super.setUp()
        delegateQueue = DispatchQueue(label: "recall-alert-test")
    }

    override func tearDown() {
        manager = nil
        delegate = nil
        delegateQueue = nil
        super.tearDown()
    }

    private func savedState(serial: UInt32?) -> TandemPumpManagerState {
        var state = TandemPumpManagerState(rawValue: [:])
        state.pumpState.pumpSerial = serial
        return state
    }

    private func makeManager(serial: UInt32?) {
        manager = TandemPumpManager(
            state: savedState(serial: serial),
            bluetooth: StubPumpBluetooth(),
            clock: ManualClock(Date(timeIntervalSinceReferenceDate: 800_000_000))
        )
    }

    private func attachHost() {
        delegate = delegate ?? MockPumpManagerDelegate()
        manager.pumpManagerDelegate = delegate
        manager.delegateQueue = delegateQueue
        delegateQueue.sync {}
    }

    func testAManagerRestoredAtLaunchWithARecalledSavedSerialOwesTheAlert() throws {
        let serial = try XCTUnwrap(RecalledPumpSerials.bundled.serials.min())
        let restored = try XCTUnwrap(TandemPumpManager(rawState: savedState(serial: serial).rawValue))

        XCTAssertTrue(restored.isRecallAlertDue)
    }

    func testAManagerRestoredAtLaunchWithASavedSerialOffTheListOwesNoAlert() throws {
        XCTAssertFalse(RecalledPumpSerials.bundled.contains(123_456))
        let restored = try XCTUnwrap(TandemPumpManager(rawState: savedState(serial: 123_456).rawValue))

        XCTAssertFalse(restored.isRecallAlertDue)
    }

    func testAManagerRestoredWithNoSavedSerialOwesNoAlert() throws {
        let restored = try XCTUnwrap(TandemPumpManager(rawState: savedState(serial: nil).rawValue))

        XCTAssertFalse(restored.isRecallAlertDue)
    }

    func testANewManagerIsNotCheckedSinceSetupChecksThePumpItPairs() throws {
        makeManager(serial: try XCTUnwrap(RecalledPumpSerials.bundled.serials.min()))

        XCTAssertFalse(manager.isRecallAlertDue)
    }

    func testTheRecallAlertWaitsForTheHostAndCarriesTheSetupStepsWording() throws {
        makeManager(serial: Self.recalledSerial)
        manager.checkSavedPumpAgainstRecall(Self.recallList)
        attachHost()
        delegate.waitForAlerts { !delegate.issuedAlerts.isEmpty }

        let alert = try XCTUnwrap(delegate.issuedAlerts.first)
        XCTAssertEqual(alert.identifier, TandemPumpManager.alertIdentifier(TandemPumpManager.pumpRecallAlertIdentifier))
        XCTAssertEqual(alert.foregroundContent?.title, "Pump Recalled")
        XCTAssertEqual(
            alert.foregroundContent?.body,
            "This pump is affected by a FDA Class 1 Device Recall. This pump's serial number is included in a list of devices which need immediate replacement and should not be used."
        )
        XCTAssertEqual(alert.backgroundContent, alert.foregroundContent)
        XCTAssertEqual(alert.interruptionLevel, .timeSensitive)
    }

    func testTheRecallAlertIsIssuedOnceHoweverOftenTheHostAttaches() {
        makeManager(serial: Self.recalledSerial)
        manager.checkSavedPumpAgainstRecall(Self.recallList)
        attachHost()
        delegate.waitForAlerts { !delegate.issuedAlerts.isEmpty }
        attachHost()
        delegate.waitForAlerts(timeout: 0.5) { delegate.issuedAlerts.count > 1 }

        XCTAssertEqual(delegate.issuedAlerts.count, 1)
        XCTAssertFalse(manager.isRecallAlertDue)
    }

    func testASavedSerialOffTheListRaisesNoAlert() {
        makeManager(serial: Self.recalledSerial + 1)
        manager.checkSavedPumpAgainstRecall(Self.recallList)
        attachHost()
        delegate.waitForAlerts(timeout: 0.5) { !delegate.issuedAlerts.isEmpty }

        XCTAssertEqual(delegate.issuedAlerts, [])
    }
}
