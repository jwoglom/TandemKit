import Foundation
import LoopKit
@testable import TandemKit
import XCTest

final class TandemPumpManagerStateEqualityTests: XCTestCase {
    private static let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testFullyPopulatedStateEqualsACopyOfItself() {
        let state = Self.populatedState()
        let copy = state

        XCTAssertEqual(copy, state)
    }

    func testStatesBuiltSeparatelyFromTheSameValuesAreEqual() {
        XCTAssertEqual(Self.populatedState(), Self.populatedState())
    }

    func testStatesWithoutAReservoirReadingAreEqual() {
        var lhs = Self.populatedState()
        lhs.lastReservoirReading = nil
        var rhs = Self.populatedState()
        rhs.lastReservoirReading = nil

        XCTAssertEqual(lhs, rhs)
    }

    func testChangingAnyStoredPropertyMakesTheStatesUnequal() {
        let base = Self.populatedState()

        for (name, mutate) in Self.mutations {
            var changed = Self.populatedState()
            mutate(&changed)
            XCTAssertFalse(changed == base, "Changing \(name) left the states equal")
        }
    }

    func testEveryStoredPropertyHasAMutation() {
        let stored = Set(Mirror(reflecting: Self.populatedState()).storedPropertyNames)
        let mutated = Set(Self.mutations.map { String($0.name.prefix { $0 != "." }) })

        XCTAssertEqual(stored.subtracting(mutated).sorted(), [], "Add a mutation for each, and compare it in ==")
        XCTAssertEqual(mutated.subtracting(stored).sorted(), [], "Mutations naming no stored property")
    }

    func testRawValueRoundTripRestoresAnEqualState() {
        var state = Self.populatedState()
        // Not persisted: a relaunch starts disconnected, re-reads the pump's settings and restarts an
        // unfinished setup.
        state.isConnected = false
        state.lastSettingsCheckedAt = nil
        state.pumpSoundsAwaitingWrite = false

        XCTAssertEqual(TandemPumpManagerState(rawValue: state.rawValue), state)
    }

    private static var mutations: [(name: String, mutate: (inout TandemPumpManagerState) -> Void)] {
        let later = t0.addingTimeInterval(60)
        return [
            ("onboarded", { $0.onboarded = false }),
            ("pumpState", { $0.pumpState.pumpSerial = 1_234_567 }),
            ("isConnected", { $0.isConnected = false }),
            ("lastReconciliation", { $0.lastReconciliation = nil }),
            ("settings", { $0.settings.maxBolus = 5 }),
            ("featureFlags", { $0.featureFlags[.controlIQSupport] = false }),
            ("latestInsulinOnBoard", { $0.latestInsulinOnBoard = nil }),
            ("pumpInsulinDuration", { $0.pumpInsulinDuration?.update(to: .hours(3), at: later) }),
            ("lastReservoirReading", { $0.lastReservoirReading = nil }),
            ("lastReservoirReading.startDate", {
                $0.lastReservoirReading = SimpleReservoirValue(startDate: later, unitVolume: 142.5)
            }),
            ("lastReservoirReading.unitVolume", {
                $0.lastReservoirReading = SimpleReservoirValue(startDate: t0, unitVolume: 140)
            }),
            ("lastReservoirReadingNeedsReport", { $0.lastReservoirReadingNeedsReport = false }),
            ("lastBatteryReading", { $0.lastBatteryReading = nil }),
            ("lastBasalStatusDate", { $0.lastBasalStatusDate = nil }),
            ("basalRateMismatchDetectedAt", { $0.basalRateMismatchDetectedAt = nil }),
            ("basalProfileUpdateFailed", { $0.basalProfileUpdateFailed = false }),
            ("historyBackfill", { $0.historyBackfill?.advanceWatermark(through: 5000) }),
            ("historyBeforePairing", { $0.historyBeforePairing = .loaded(through: 7, since: t0) }),
            ("controlHandoff", { $0.controlHandoff = .released(at: later) }),
            ("adoptedFromAnotherController", { $0.adoptedFromAnotherController = true }),
            ("foreignSessionDetectedAt", { $0.foreignSessionDetectedAt = later }),
            ("deliveryOdometer", { $0.deliveryOdometer = PumpDeliveryTotal(pumpSerial: 1, startingAfter: 9000, readAt: later) }),
            ("bolusUnderWay", { $0.bolusUnderWay = BolusUnderWay(bolusId: 7, startedAt: t0, units: 1, endsAt: later) }),
            ("pumpClockAnchors", { $0.pumpClockAnchors.record(PumpClockAnchor(sequenceNum: 9000, pumpTimeSec: 600_000_000, phoneDate: later), pumpSerial: 1) }),
            ("heldHistory", { $0.heldHistory.update(examined: [], held: [Data([0x30]): 0], now: later) }),
            ("bolusReportLedger", { $0.bolusReportLedger.markFinalized(raw: Data([0x20, 0x04]), units: 1) }),
            ("reportedBasal", { $0.reportedBasal.prune(now: later.addingTimeInterval(.days(3))) }),
            ("reportedBasal.reconciledThrough", { $0.reportedBasal.reconcile(through: 5000) }),
            ("lastTempRateEventRaw", { $0.lastTempRateEventRaw = nil }),
            ("lastBolusEventRaw", { $0.lastBolusEventRaw = nil }),
            ("manualTempRates", { $0.manualTempRates = [:] }),
            ("deliveryTransitions", { $0.deliveryTransitions.lastConfirmedObservation = later }),
            ("bolusState", { $0.bolusState = .noBolus }),
            ("insulinType", { $0.insulinType = .humalog }),
            ("bolusDose", { $0.bolusDose = nil }),
            ("bolusDose.deliveredUnits", { $0.bolusDose?.deliveredUnits = 2 }),
            ("pendingBolusFinalization", { $0.pendingBolusFinalization = nil }),
            ("pendingBolusFinalization.deliveredUnits", { $0.pendingBolusFinalization?.deliveredUnits = 0.5 }),
            ("basalDose", { $0.basalDose = UnfinalizedDose(basalRate: 0.8, insulinType: .novolog, startDate: t0) }),
            ("basalDose.estimatedEndDate", { $0.basalDose.estimatedEndDate = later }),
            ("basalRateSchedule", {
                $0.basalRateSchedule = BasalRateSchedule(dailyItems: [RepeatingScheduleValue(startTime: 0, value: 0.9)])!
            }),
            ("hasSyncedBasalRateSchedule", { $0.hasSyncedBasalRateSchedule = false }),
            ("autoAcknowledgeBasalAlerts", { $0.autoAcknowledgeBasalAlerts = false }),
            ("useSilentTones", { $0.useSilentTones = false }),
            ("currentPumpTime", { $0.currentPumpTime = nil }),
            ("lastPumpTimeCheckDate", { $0.lastPumpTimeCheckDate = nil }),
            ("pumpTimeCheckUTCOffset", { $0.pumpTimeCheckUTCOffset = nil }),
            ("lastPumpClockStep", { $0.lastPumpClockStep = nil }),
            ("lastSettingsCheckedAt", { $0.lastSettingsCheckedAt = nil }),
            ("quickBolusAnnun", { $0.quickBolusAnnun = nil }),
            ("reminderAnnun", { $0.reminderAnnun = nil }),
            ("alertAnnun", { $0.alertAnnun = nil }),
            ("alarmAnnun", { $0.alarmAnnun = nil }),
            ("generalAnnun", { $0.generalAnnun = nil }),
            ("pumpSoundsAwaitingWrite", { $0.pumpSoundsAwaitingWrite = false }),
            ("quickBolusEnabled", { $0.quickBolusEnabled = nil }),
            ("quickBolusEntryType", { $0.quickBolusEntryType = nil }),
            ("quickBolusIncrementUnits", { $0.quickBolusIncrementUnits = nil }),
            ("quickBolusIncrementCarbs", { $0.quickBolusIncrementCarbs = nil }),
            ("quickBolusStatus", { $0.quickBolusStatus = nil }),
            ("maxBasalLimitMilliunits", { $0.maxBasalLimitMilliunits = nil }),
            ("maxBasalLimitDefaultMilliunits", { $0.maxBasalLimitDefaultMilliunits = nil }),
            ("maxBolusLimitMilliunits", { $0.maxBolusLimitMilliunits = nil }),
            ("maxBolusLimitDefaultMilliunits", { $0.maxBolusLimitDefaultMilliunits = nil }),
            ("useControlIQ", { $0.useControlIQ = false }),
            ("controlIQEndedAt", { $0.controlIQEndedAt = nil }),
            ("pendingEnableClosedLoop", { $0.pendingEnableClosedLoop = false }),
            ("controlIQEnabled", { $0.controlIQEnabled = nil }),
            ("controlIQUserMode", { $0.controlIQUserMode = .exercise }),
            ("controlIQWeightLbs", { $0.controlIQWeightLbs = nil }),
            ("controlIQWeightUnit", { $0.controlIQWeightUnit = .pounds }),
            ("controlIQTotalDailyInsulin", { $0.controlIQTotalDailyInsulin = nil }),
            ("lastControlIQUpdate", { $0.lastControlIQUpdate = nil }),
            ("cgmSessionState", { $0.cgmSessionState = .stopped }),
            ("lastCGMStatusUpdate", { $0.lastCGMStatusUpdate = nil }),
            ("alertSnoozeEnabled", { $0.alertSnoozeEnabled = false }),
            ("alertSnoozeDuration", { $0.alertSnoozeDuration = .minutes(10) }),
            ("notificationCount", { $0.notificationCount = nil }),
            ("lastNotificationUpdate", { $0.lastNotificationUpdate = nil }),
            ("issuedAlertIdentifiers", { $0.issuedAlertIdentifiers.remove("alert-7") }),
            ("pumpClockSkewAlertIssued", { $0.pumpClockSkewAlertIssued = false }),
            ("heldHistoryAlertIssued", { $0.heldHistoryAlertIssued = false }),
            ("reportedPumpAlarmIdentifiers", { $0.reportedPumpAlarmIdentifiers = [] }),
            ("forwardCGMAlerts", { $0.forwardCGMAlerts = false }),
            ("lastSiteChangeDate", { $0.lastSiteChangeDate = nil }),
            ("lastCartridgeChangeDate", { $0.lastCartridgeChangeDate = nil }),
            ("lastCannulaFillAmount", { $0.lastCannulaFillAmount = nil }),
            ("lastPumpSerial", { $0.lastPumpSerial = nil })
        ]
    }

    private static func populatedState() -> TandemPumpManagerState {
        let pumpSerial: UInt32 = 9_876_543
        let bolusDose = UnfinalizedDose(
            units: 2.4,
            duration: .seconds(120),
            activationType: .manualNoRecommendation,
            insulinType: .novolog,
            bolusId: 2004,
            now: t0
        )
        bolusDose.recordDeliveryStart(t0.addingTimeInterval(4), now: t0.addingTimeInterval(10))
        bolusDose.deliveredUnits = 1.1
        let pendingBolus = UnfinalizedDose(
            units: 1.5,
            duration: .seconds(75),
            activationType: .automatic,
            insulinType: .novolog,
            bolusId: 2003,
            now: t0.addingTimeInterval(-.minutes(30))
        )

        var state = TandemPumpManagerState(rawValue: [:])
        state.onboarded = true
        state.pumpState = PumpState(
            peripheralUuid: "6A9E3B1C-0000-4000-8000-000000000001",
            derivedSecret: Data([0x01, 0x02, 0x03, 0x04]),
            serverNonce: Data([0x05, 0x06, 0x07, 0x08]),
            timeSinceReset: 123_456,
            apiVersion: ApiVersion(major: 3, minor: 5),
            pumpSerial: pumpSerial,
            modelNumber: 21,
            softwareName: "t:slim X2",
            pumpModel: .TSLIM_X2
        )
        state.isConnected = true
        state.lastReconciliation = t0
        state.settings = TandemPumpManagerSettings(maxBolus: 9.5, maxTempBasalRate: 4.2, maxBasalScheduleEntry: 1.5)
        state.featureFlags = TandemFeatureFlags(overrides: [.controlIQSupport: true])
        state.latestInsulinOnBoard = 3.2
        state.pumpInsulinDuration = PumpInsulinDuration(.hours(5))
        state.lastReservoirReading = SimpleReservoirValue(startDate: t0, unitVolume: 142.5)
        state.lastReservoirReadingNeedsReport = true
        state.lastBatteryReading = .init(date: t0.addingTimeInterval(-120), chargeRemaining: 0.65, isCharging: true)
        state.lastBasalStatusDate = t0
        state.basalRateMismatchDetectedAt = t0
        state.basalProfileUpdateFailed = true
        state.historyBackfill = HistoryBackfillState(
            pumpSerial: pumpSerial,
            watermark: 4321,
            firstSeenFloor: t0.addingTimeInterval(-.hours(24)),
            undatableThroughSequenceNum: 4000,
            preServiceThroughSequenceNum: 4100,
            serviceStartDate: t0.addingTimeInterval(-.hours(6))
        )
        state.historyBeforePairing = .floored
        state.controlHandoff = .needsPairing(since: t0)
        state.pumpClockAnchors.record(PumpClockAnchor(sequenceNum: 4321, pumpTimeSec: 590_000_000, phoneDate: t0), pumpSerial: pumpSerial)
        state.heldHistory.update(examined: [], held: [Data([0x20, 0x09]): 0], now: t0)
        state.bolusReportLedger = BolusReportLedger(
            trackingSince: t0.addingTimeInterval(-.hours(48)),
            entries: [
                .init(
                    bolusId: 2004,
                    pumpSerial: pumpSerial,
                    origin: .commanded,
                    raw: Data([0x20, 0x04]),
                    eventDate: t0,
                    automatic: false,
                    isFinalized: false
                )
            ]
        )
        state.reportedBasal = ReportedBasalLedger(
            trackingSince: t0.addingTimeInterval(-.hours(48)),
            rows: [
                .init(kind: .basal, raw: Data([0x30]), date: t0.addingTimeInterval(-.hours(1)), end: t0.addingTimeInterval(-.hours(1)), rate: 0.8, isMutable: false),
                .init(kind: .tempBasal, raw: Data([0x31]), date: t0, end: t0.addingTimeInterval(.minutes(30)), rate: 1.75, isMutable: true, tempRateId: 17)
            ]
        )
        state.reportedBasal.track(pumpSerial: pumpSerial, after: 4000)
        state.reportedBasal.reconcile(through: 4300)
        state.lastTempRateEventRaw = Data([0x01, 0x02, 0x40, 0xE2, 0x01, 0x00, 0x11, 0x00, 0x00, 0x00])
        state.lastBolusEventRaw = Data([0x01, 0x01, 0x40, 0xE2, 0x01, 0x00, 0x2A, 0x00, 0x00, 0x00])
        state.manualTempRates = [Data([0x01, 0x02, 0x40, 0xE2, 0x01, 0x00, 0x12, 0x00, 0x00, 0x00]): t0]
        state.bolusState = .inProgress(bolusDose.toDoseEntry(isMutable: true, now: t0))
        state.insulinType = .novolog
        state.bolusDose = bolusDose
        state.pendingBolusFinalization = pendingBolus
        state.basalDose = UnfinalizedDose(
            tempRate: 1.75,
            duration: .minutes(30),
            automatic: true,
            insulinType: .novolog,
            startDate: t0,
            tempRateId: 17
        )
        state.basalRateSchedule = BasalRateSchedule(
            dailyItems: [
                RepeatingScheduleValue(startTime: 0, value: 0.8),
                RepeatingScheduleValue(startTime: .hours(6), value: 1.1)
            ],
            timeZone: TimeZone(secondsFromGMT: 0)!
        )!
        state.hasSyncedBasalRateSchedule = true
        state.autoAcknowledgeBasalAlerts = true
        state.useSilentTones = true
        state.currentPumpTime = t0.addingTimeInterval(30)
        state.lastPumpTimeCheckDate = t0
        state.pumpTimeCheckUTCOffset = -4 * 3600
        state.lastPumpClockStep = PumpClockStep(foundAt: t0, by: -3600)
        state.lastSettingsCheckedAt = t0
        state.quickBolusAnnun = .audioHigh
        state.reminderAnnun = .audioMedium
        state.alertAnnun = .audioLow
        state.alarmAnnun = .vibrate
        state.generalAnnun = .audioHigh
        state.pumpSoundsAwaitingWrite = true
        state.quickBolusEnabled = true
        state.quickBolusEntryType = 1
        state.quickBolusIncrementUnits = 500
        state.quickBolusIncrementCarbs = 2000
        state.quickBolusStatus = 1
        state.maxBasalLimitMilliunits = 4200
        state.maxBasalLimitDefaultMilliunits = 3000
        state.maxBolusLimitMilliunits = 9500
        state.maxBolusLimitDefaultMilliunits = 10000
        state.useControlIQ = true
        state.controlIQEndedAt = t0.addingTimeInterval(-.hours(2))
        state.pendingEnableClosedLoop = true
        state.controlIQEnabled = true
        state.controlIQUserMode = .sleep
        state.controlIQWeightLbs = 154
        state.controlIQWeightUnit = .kilograms
        state.controlIQTotalDailyInsulin = 42
        state.lastControlIQUpdate = t0
        state.cgmSessionState = .active
        state.lastCGMStatusUpdate = t0
        state.alertSnoozeEnabled = true
        state.alertSnoozeDuration = .minutes(25)
        state.notificationCount = 3
        state.lastNotificationUpdate = t0
        state.issuedAlertIdentifiers = ["alarm-2", "alert-7"]
        state.pumpClockSkewAlertIssued = true
        state.heldHistoryAlertIssued = true
        state.reportedPumpAlarmIdentifiers = ["alarm.occlusion.2"]
        state.forwardCGMAlerts = true
        state.lastSiteChangeDate = t0.addingTimeInterval(-.hours(50))
        state.lastCartridgeChangeDate = t0.addingTimeInterval(-.hours(26))
        state.lastCannulaFillAmount = 0.3
        state.lastPumpSerial = pumpSerial
        return state
    }
}

extension Mirror {
    /// Property wrappers store `name` as `_name`, and `lazy` as `$__lazy_storage_$_name`.
    var storedPropertyNames: [String] {
        children.compactMap(\.label).map { label in
            for prefix in ["$__lazy_storage_$_", "_"] where label.hasPrefix(prefix) {
                return String(label.dropFirst(prefix.count))
            }
            return label
        }
    }
}
