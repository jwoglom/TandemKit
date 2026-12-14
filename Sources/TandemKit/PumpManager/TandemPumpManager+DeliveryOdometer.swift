import Foundation
import LoopKit

/// A bolus the last status read found the pump giving, whoever started it.
struct BolusUnderWay: Equatable {
    var bolusId: Int
    var startedAt: Date
    var units: Double
    var endsAt: Date
}

extension TandemPumpManager: PumpDeliveryOdometer {
    static let deliveryRecordTypes = [
        BolusCompletedHistoryLog.typeId,
        BolexCompletedHistoryLog.typeId,
        BasalDeliveryHistoryLog.typeId,
        PumpingSuspendedHistoryLog.typeId
    ]

    /// The history total, plus what a bolus under way at that read had given by the pump's rate: its
    /// `BolusCompleted` is only written at its end.
    public var deliveredUnits: (units: Double, at: Date)? {
        guard let total = state.deliveryOdometer, total.pumpSerial == historyLogStoreSerial?.rawValue else {
            return nil
        }
        var units = total.units
        if let bolus = state.bolusUnderWay, !total.hasCounted(bolusId: bolus.bolusId), total.readAt < bolus.endsAt {
            let elapsed = max(0, total.readAt.timeIntervalSince(bolus.startedAt))
            units += min(bolus.units, elapsed / estimatedDuration(toBolus: 1))
        }
        return (TandemPumpCapabilities.roundToReportingResolution(units), total.readAt)
    }

    /// The pump's records are in milliunits.
    public var deliveryPulseUnits: Double { 0.001 }

    /// A malfunction ends delivery, but the manager keeps no reading of one that outlasts it.
    public var deliveredUnitsAreFinal: Bool { false }

    public var bolusUnderWayEndsAt: Date? {
        state.bolusUnderWay?.endsAt
    }

    /// A sync, then the history pass it starts: true once that pass has counted through the pump's newest record.
    public func refreshDeliveredUnits() async -> Bool {
        let asked = now
        let synced: Date? = await withCheckedContinuation { continuation in
            syncPumpData { continuation.resume(returning: $0) }
        }
        guard synced != nil, state.featureFlags.historyBackfill, countsDelivery else {
            return false
        }
        let deadline = Date().addingTimeInterval(deliveryRefreshTimeout)
        while Date() < deadline {
            if let readAt = state.deliveryOdometer?.readAt, readAt >= asked {
                return true
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        logger.warning("No history pass counted the pump's delivery within \(deliveryRefreshTimeout) s")
        return false
    }

    func noteBolusUnderWay(_ response: CurrentBolusStatusResponse) {
        guard response.status == .delivering || response.status == .requesting else {
            if state.bolusUnderWay != nil {
                state.bolusUnderWay = nil
            }
            return
        }
        if state.bolusUnderWay?.bolusId == response.bolusId {
            return
        }
        let units = Double(response.requestedVolume) / 1000
        let startedAt = response.timestamp == 0 ? now : min(hostDate(forPumpDate: response.timestampDate), now)
        state.bolusUnderWay = BolusUnderWay(
            bolusId: response.bolusId,
            startedAt: startedAt,
            units: units,
            endsAt: startedAt.addingTimeInterval(estimatedDuration(toBolus: units))
        )
    }

    /// A total once started is kept up with the flag off, since a loan made under it may still be out.
    var countsDelivery: Bool {
        state.featureFlags.deviceHandoff || state.adoptedFromAnotherController || state.deliveryOdometer != nil
    }

    /// Inside a history pass, once it has read the store.
    func advanceDeliveryOdometer(
        after outcome: HistoryBackfillCoordinator.TickOutcome,
        pumpSerial serial: HistoryLogSyncIdentifier.PumpSerial
    ) {
        guard countsDelivery, let pumpEnd = outcome.pumpSequenceRange?.upperBound else {
            return
        }
        let counted = state.deliveryOdometer.flatMap { $0.pumpSerial == serial.rawValue ? $0 : nil }
        if var total = counted, total.throughSequenceNum >= pumpEnd {
            total.markRead(at: outcome.startedAt, pumpTimeSec: Self.pumpTime(at: outcome))
            state.deliveryOdometer = total
            return
        }
        guard outcome.readsThroughPumpEnd, let covered = outcome.sessionCovered else {
            // A pass reads nothing while the pump's newest record is under a floor, as it is right after a pairing.
            if counted == nil, outcome.bookkeeping.readable(pumpEnd ... pumpEnd) == nil {
                startDeliveryOdometer(at: pumpEnd, outcome: outcome, pumpSerial: serial)
            }
            return
        }
        guard var total = counted else {
            startDeliveryOdometer(at: covered.upperBound, outcome: outcome, pumpSerial: serial)
            return
        }
        let uncounted = (total.throughSequenceNum + 1) ... covered.upperBound
        do {
            let prunedBelow = try historyLogStore.prunedBelowSequenceNum(pumpSerial: serial.rawValue) ?? 0
            let unreadable = outcome.bookkeeping.unreadableThroughSequenceNum.map { $0 >= uncounted.lowerBound } ?? false
            guard prunedBelow <= uncounted.lowerBound, !unreadable else {
                logger.error("Pump history after record \(total.throughSequenceNum) can no longer be read; the delivered total starts over")
                startDeliveryOdometer(at: covered.upperBound, outcome: outcome, pumpSerial: serial)
                return
            }
            guard covered.lowerBound <= uncounted.lowerBound,
                  try historyLogStore.missingRanges(pumpSerial: serial.rawValue, in: uncounted).isEmpty
            else {
                guard outcome.isDeepBackfillComplete else {
                    logger.info("The delivered total waits for history after record \(total.throughSequenceNum)")
                    return
                }
                logger.error("The history walk ended short of record \(total.throughSequenceNum); the delivered total starts over")
                startDeliveryOdometer(at: covered.upperBound, outcome: outcome, pumpSerial: serial)
                return
            }
            let logs = try historyLogStore.logs(pumpSerial: serial.rawValue, ofTypes: Self.deliveryRecordTypes, in: uncounted)
            total.count(logs.map { $0.parsed() })
        } catch {
            logger.error("Could not read the history log store for the delivered total: \(error)")
            return
        }
        total.throughSequenceNum = covered.upperBound
        total.markRead(at: outcome.startedAt, pumpTimeSec: Self.pumpTime(at: outcome))
        state.deliveryOdometer = total
    }

    /// The pump's clock when the pass began, carried from the anchor's own read to `startedAt` on the phone's.
    private static func pumpTime(at outcome: HistoryBackfillCoordinator.TickOutcome) -> UInt32? {
        guard case let .anchor(anchor) = outcome.clock else {
            return nil
        }
        let sinceAnchor = outcome.startedAt.timeIntervalSince(anchor.phoneDate).rounded()
        return Int64(exactly: sinceAnchor).flatMap { UInt32(exactly: Int64(anchor.pumpTimeSec) + $0) }
    }

    private func startDeliveryOdometer(
        at sequenceNum: UInt32,
        outcome: HistoryBackfillCoordinator.TickOutcome,
        pumpSerial serial: HistoryLogSyncIdentifier.PumpSerial
    ) {
        var total = PumpDeliveryTotal(pumpSerial: serial.rawValue, startingAfter: sequenceNum, readAt: outcome.startedAt)
        total.readPumpTimeSec = Self.pumpTime(at: outcome)
        state.deliveryOdometer = total
    }
}
