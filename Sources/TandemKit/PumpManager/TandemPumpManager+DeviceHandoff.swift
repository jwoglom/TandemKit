import CoreBluetooth
import Foundation
import LoopKit

extension TandemPumpManager: ExclusiveDeviceControl {
    public var isControlReleased: Bool {
        state.controlHandoff.isReleased
    }

    public var isControlReady: Bool {
        state.controlHandoff.isHolding && state.isConnected
    }

    /// Always: the pump takes a new controller only by pairing, which starts from a scan.
    public static func takeControlNeedsSearch(adopting _: SharedDeviceConfiguration, localState _: [String: Any]?) -> Bool {
        true
    }

    /// CoreBluetooth's identifier for the pump is this device's own, and survives the pairing key.
    public var localState: [String: Any]? {
        state.pumpState.peripheralUuid.map { [TandemPumpManagerState.localPeripheralKey: $0] }
    }

    public func exportConfiguration() -> SharedDeviceConfiguration {
        SharedDeviceConfiguration(
            managerIdentifier: pluginIdentifier,
            asOf: now,
            deliveredUnits: deliveredUnits?.units,
            state: state.exportedForAnotherController(at: now).rawValue
        )
    }

    /// Nil while this controller holds the pump, or is taking it with a key it holds.
    var controlRefusal: PumpCommError? {
        switch state.controlHandoff {
        case .holding, .taking:
            return nil
        case .released:
            return .controlReleased
        case .needsPairing:
            return .controlNeedsPairing
        }
    }

    var mayReconnect: Bool {
        isPaired && controlRefusal == nil && !connectsOnDemand
    }

    /// Only the controller that started a bolus can follow it to its end, and only a read settles an unconfirmed one.
    public var releaseRefusal: ControlReleaseRefusal? {
        if state.bolusDose?.isUnconfirmed == true {
            return .deliveryIsUncertain
        }
        return isBolusInFlight ? .bolusIsRunning : nil
    }

    /// The pump goes on delivering what it was given, so what the host holds is finalized as at a deletion.
    /// The key is kept: until another controller pairs, the pump still takes it.
    public func releaseControl() {
        guard !state.controlHandoff.isReleased else {
            return
        }
        if let refusal = releaseRefusal {
            logger.warning("Release refused: \(refusal)")
            return
        }
        logger.info("Releasing control of the pump")
        state.controlHandoff = .released(at: now)
        telemetryScheduler.cancelAll()
        notifyDelegateStateUpdated()
        // A command job: behind whatever was running, whose reads may still change what is held.
        bluetooth.ensureConnected { _ in
            self.finalizeHeldDosesForDeactivation(reportingPumpRemoved: false)
            self.bluetooth.disconnect()
        }
    }

    public func takeControl() {
        guard state.controlHandoff.isReleased else {
            logger.info("takeControl while \(state.controlHandoff); nothing to do")
            return
        }
        guard isPaired else {
            requirePairing()
            return
        }
        logger.info("Taking control of the pump with the key held")
        bluetooth.forgetHandshakeFailures()
        state.controlHandoff = .taking(since: now)
        notifyDelegateStateUpdated()
        syncPumpData(completion: nil)
    }

    /// A pairing ends the other controller's key at the pump, so no window is kept in which both may run it.
    public func takeControl(supersedingAnotherControllerUntil _: Date?) {
        takeControl()
    }

    /// The user chose this controller after another took the pump: what is left is to pair it again.
    public func takeControlLiftingRefusal() {
        guard state.foreignSessionDetectedAt != nil else {
            takeControl()
            return
        }
        logger.info("Lifting the refusal after another controller's pairing; the pump has to be paired again")
        state.foreignSessionDetectedAt = nil
        notifyDelegateStateUpdated()
    }

    public func stopSupersedingAnotherController() {}

    /// Another controller paired the pump while this one held it. The pump takes nothing more from this one
    /// until it is paired again, which `takeControlLiftingRefusal` and then `pairToTakeControl` do.
    public var refusesSessions: Bool {
        state.foreignSessionDetectedAt != nil && state.controlHandoff.needsPairing
    }

    public var foreignSessionDetectedAt: Date? {
        state.foreignSessionDetectedAt
    }

    /// A cartridge has no set life, and the pump no session that ends.
    public var deliveryStartedAt: Date? { nil }
    public var deliveryEndsAt: Date? { nil }

    /// Connects for each command or read and drops the link once idle; a watch sets it, where every
    /// notification on an open link wakes the app. Alarms then show at the next contact.
    public func setConnectsOnDemand(_ onDemand: Bool) {
        connectsOnDemand = onDemand
    }

    public func releaseLink() {
        bluetooth.releaseLink()
    }

    public func readStatusIfOlder(than age: TimeInterval, completion: @escaping (Date?) -> Void) {
        guard controlRefusal == nil else {
            completion(state.lastReconciliation)
            return
        }
        if let lastSync = state.lastReconciliation, now.timeIntervalSince(lastSync) <= age,
           state.bolusDose?.isUnconfirmed != true
        {
            completion(lastSync)
            return
        }
        syncPumpData(onlyIfIdle: true, completion: completion)
    }

    /// Takes a pump that another controller has paired with since, or that this one never paired with.
    /// The pump must be showing its pairing code. Fails with `pairedPumpIsAnother`, keeping nothing of the
    /// pairing, when the pump is not the one handed off.
    public func pairToTakeControl(code: String, peripheral: CBPeripheral, completion: @escaping (Error?) -> Void) {
        forgetPairingKey()
        takeControl(pairingWith: code, peripheral: peripheral, completion: completion)
    }

    /// `pairToTakeControl` without the scan's result, for a controller with no screen to choose a pump on.
    public func pairToTakeControl(
        code: String,
        searchingFor timeout: TimeInterval = 60,
        completion: @escaping (Error?) -> Void
    ) {
        searchForPumpShowingItsCode(for: timeout) { [weak self] scan in
            guard let self, let scan else {
                completion(PumpCommError.pumpNotConnected)
                return
            }
            self.pairToTakeControl(code: code, peripheral: scan.peripheral, completion: completion)
        }
    }

    /// Any pump at its code step: one that is not the user's refuses the code, and the serial is checked once paired.
    /// Nothing a pump advertises is known to name it, and a search held to a name or an identifier can find nothing.
    func searchForPumpShowingItsCode(for timeout: TimeInterval, completion: @escaping (TandemPumpScan?) -> Void) {
        let found = HandoffScanResult()
        let started = bluetooth.startScan { [weak self] scan in
            guard let self, scan.pairingStep == TandemPumpScan.codePairingStep, found.take() else {
                return
            }
            self.bluetooth.stopScan()
            completion(scan)
        }
        guard started else {
            completion(nil)
            return
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard found.take() else {
                return
            }
            self?.bluetooth.stopScan()
            completion(nil)
        }
    }

    /// Test seam: on Linux a pairing is staged by seeding the key, which `pairToTakeControl` would forget.
    func takeControl(pairingWith code: String, peripheral: CBPeripheral, completion: @escaping (Error?) -> Void) {
        bluetooth.forgetHandshakeFailures()
        if state.adoptedFromAnotherController {
            // The lender reported everything up to this pairing itself.
            state.historyBeforePairing = .held
        }
        pairPump(code: code, peripheral: peripheral) { error in
            if let error {
                self.logger.error("Pairing to take control failed: \(error.localizedDescription)")
                completion(error)
                return
            }
            self.confirmPairedPumpIsTheOneHandedOff(completion: completion)
        }
    }

    private func confirmPairedPumpIsTheOneHandedOff(completion: @escaping (Error?) -> Void) {
        // `.taking` lets this job's connect through; the pairing's session is up, so it writes nothing.
        state.controlHandoff = .taking(since: now)
        bluetooth.ensureConnected { error in
            // A link up with no key is no pairing, and nothing would reconnect it.
            if let error = error ?? (self.isPaired ? nil : PumpCommError.pumpNotConnected) {
                self.requirePairing()
                completion(error)
                return
            }
            let serial = self.bluetooth.write(PumpVersionBRequest())?.serialNumber
                ?? self.bluetooth.write(PumpVersionRequest())?.serialNum
            if let expected = self.state.lastPumpSerial, let serial, serial != expected {
                self.logger.error("Paired a pump other than the one handed off; forgetting the pairing")
                self.forgetPairingKey()
                self.requirePairing()
                self.bluetooth.disconnect()
                completion(PumpCommError.pairedPumpIsAnother)
                return
            }
            self.controlBecameReady()
            completion(nil)
            if self.canNotifyDelegate {
                self.syncPumpData(onlyIfIdle: true, completion: nil)
            }
        }
    }

    /// Called with a session up. A key the pump took after a release means no other controller paired.
    func controlBecameReady() {
        guard state.controlHandoff.isTaking else {
            return
        }
        logger.info("Control of the pump taken")
        state.controlHandoff = .holding
        state.foreignSessionDetectedAt = nil
        notifyDelegateStateUpdated()
        pumpDelegate.notify { $0?.deviceManagerControlDidBecomeReady(self) }
    }

    /// The pump ends every handshake with the key held. While taking, or for a controller the pump was lent
    /// to, that is another controller's pairing; for any other manager it stays a connection issue.
    func handshakeKeepsFailing() {
        let wasHolding = state.controlHandoff.isHolding
        guard state.controlHandoff.isTaking || (state.adoptedFromAnotherController && wasHolding) else {
            return
        }
        logger.error("The pump no longer takes this controller's key; it has to be paired again")
        if wasHolding {
            // A take after this controller's own release expects the borrower's pairing; this one did not.
            state.foreignSessionDetectedAt = now
        }
        requirePairing()
    }

    private func requirePairing() {
        guard !state.controlHandoff.needsPairing else {
            return
        }
        state.controlHandoff = .needsPairing(since: now)
        state.isConnected = false
        notifyDelegateStateUpdated()
    }

    private func forgetPairingKey() {
        state.pumpState.derivedSecret = nil
        state.pumpState.serverNonce = nil
        state.pumpState.pincode = nil
    }
}

public enum ControlReleaseRefusal: Equatable {
    case bolusIsRunning
    case deliveryIsUncertain
}

/// A scan callback and its timeout race to answer once.
private final class HandoffScanResult {
    private let lock = NSLock()
    private var taken = false

    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !taken else {
            return false
        }
        taken = true
        return true
    }
}

extension TandemPumpManagerState {
    static let localPeripheralKey = "peripheralUuid"

    /// What another controller needs to run this pump, and nothing that is this one's: no pairing key (the
    /// pump would not take it from a second device), no ledgers, no held doses, no readings.
    func exportedForAnotherController(at date: Date) -> TandemPumpManagerState {
        var shared = TandemPumpManagerState(basalRateSchedule: basalRateSchedule)
        shared.onboarded = true
        shared.settings = settings
        shared.featureFlags = featureFlags
        shared.insulinType = insulinType
        shared.pumpInsulinDuration = pumpInsulinDuration
        shared.hasSyncedBasalRateSchedule = hasSyncedBasalRateSchedule
        shared.useControlIQ = useControlIQ
        shared.autoAcknowledgeBasalAlerts = autoAcknowledgeBasalAlerts
        shared.useSilentTones = useSilentTones
        shared.forwardCGMAlerts = forwardCGMAlerts
        shared.lastSiteChangeDate = lastSiteChangeDate
        shared.lastCartridgeChangeDate = lastCartridgeChangeDate
        shared.lastCannulaFillAmount = lastCannulaFillAmount
        shared.lastPumpSerial = lastPumpSerial
        shared.pumpState.pumpSerial = pumpState.pumpSerial
        shared.pumpState.modelNumber = pumpState.modelNumber
        shared.pumpState.pumpModel = pumpState.pumpModel
        // The host's rows under ids already used outlive the hand-off, so the next ids minted must be past them.
        shared.lastTempRateEventRaw = lastTempRateEventRaw
        shared.lastBolusEventRaw = lastBolusEventRaw
        shared.controlHandoff = .needsPairing(since: date)
        shared.adoptedFromAnotherController = true
        shared.historyBeforePairing = .held
        return shared
    }

    init?(adopting configuration: SharedDeviceConfiguration, localState: [String: Any]?) {
        guard configuration.managerIdentifier == TandemPumpManager.pluginIdentifier else {
            return nil
        }
        self.init(rawValue: configuration.state)
        pumpState.derivedSecret = nil
        pumpState.serverNonce = nil
        pumpState.pincode = nil
        pumpState.peripheralUuid = localState?[Self.localPeripheralKey] as? String
        controlHandoff = .needsPairing(since: configuration.asOf)
        adoptedFromAnotherController = true
        historyBeforePairing = .held
    }
}
