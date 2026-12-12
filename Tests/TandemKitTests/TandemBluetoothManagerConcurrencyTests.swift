import CoreBluetooth
import Foundation
@testable import TandemKit
import XCTest

// CBPeripheral cannot be constructed on Apple platforms, and the virtual pump's needs a central.
#if os(Linux) && !TANDEMKIT_VIRTUAL_PUMP

/// The central's callbacks and the command queue's connect jobs touch the same references from two
/// threads. Each callback here hands over a fresh object, so a read the other thread does not
/// synchronize can land on one just released and crash the run.
@available(macOS 13.0, iOS 14.0, *) final class TandemBluetoothManagerConcurrencyTests: XCTestCase {
    private var bluetooth: TandemBluetoothManager!
    private var manager: TandemPumpManager!
    private let centralQueue = DispatchQueue(label: "TandemBluetoothManagerConcurrencyTests.central")

    override func setUp() {
        super.setUp()
        bluetooth = TandemBluetoothManager()
        manager = TandemPumpManager(state: TandemPumpManagerState(rawValue: [:]), bluetooth: bluetooth)
        bluetooth.manager?.state = .poweredOn
    }

    override func tearDown() {
        bluetooth.deactivate()
        manager = nil
        bluetooth = nil
        super.tearDown()
    }

    /// https://github.com/jwoglom/tandemkit-stress/issues/25
    func testConnectCallbacksDuringConnectJobsLetEveryJobCompleteOnce() throws {
        let bluetooth: TandemBluetoothManager = self.bluetooth
        let central = try XCTUnwrap(bluetooth.manager)
        let centralQueue = self.centralQueue
        // Each pairing connect gives up at once and leaves its completion armed, so the didConnect
        // sent after it installs its peripheral while the next jobs read it.
        bluetooth.pairingTimeout = .milliseconds(1)
        let jobs = DispatchGroup()
        let callbacks = DispatchGroup()

        for _ in 0 ..< 200 {
            jobs.enter()
            bluetooth.connect(CBPeripheral(identifier: UUID())) { _ in
                centralQueue.async(group: callbacks) {
                    bluetooth.centralManager(central, didConnect: CBPeripheral(identifier: UUID()))
                }
                DispatchQueue.global().async(group: callbacks) {
                    bluetooth.disconnect()
                }
                jobs.leave()
            }
            jobs.enter()
            bluetooth.ensureConnected { _ in jobs.leave() }
        }

        XCTAssertEqual(jobs.wait(timeout: .now() + 60), .success, "a connect job never completed")
        XCTAssertEqual(callbacks.wait(timeout: .now() + 10), .success, "a central callback never returned")

        let finished = expectation(description: "a command after the race completes")
        var result: Error?
        bluetooth.ensureConnected { error in
            result = error
            finished.fulfill()
        }
        wait(for: [finished], timeout: 10)
        guard let result, case PumpCommError.pumpNotConnected = result else {
            return XCTFail("expected pumpNotConnected for an unpaired pump, got \(String(describing: result))")
        }
        XCTAssertFalse(manager.state.isConnected)
    }

    func testScanResultsDuringScanRestartsReachOnlyTheCurrentScan() throws {
        let bluetooth: TandemBluetoothManager = self.bluetooth
        let central = try XCTUnwrap(bluetooth.manager)
        let rssi = NSNumber(value: -50)

        DispatchQueue.concurrentPerform(iterations: 900) { iteration in
            switch iteration % 3 {
            case 0:
                _ = bluetooth.startScan { _ in }
            case 1:
                bluetooth.stopScan()
            default:
                bluetooth.centralManager(central, didDiscover: CBPeripheral(identifier: UUID()), advertisementData: [:], rssi: rssi)
            }
        }

        let pump = CBPeripheral(identifier: UUID(), name: "Tandem Mobi")
        var found: [String] = []
        let started = bluetooth.startScan { found.append($0.bleIdentifier) }
        XCTAssertTrue(started)
        bluetooth.centralManager(central, didDiscover: pump, advertisementData: [:], rssi: rssi)
        bluetooth.stopScan()
        bluetooth.centralManager(central, didDiscover: CBPeripheral(identifier: UUID()), advertisementData: [:], rssi: rssi)

        XCTAssertEqual(found, [pump.identifier.uuidString])
    }
}

#endif
