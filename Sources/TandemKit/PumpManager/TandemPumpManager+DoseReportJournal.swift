import Foundation
import LoopKit

extension TandemPumpManager {
    func journal(_ checked: [(event: NewPumpEvent, repair: String?)], source: DoseReportJournal.Source) {
        guard !checked.isEmpty else { return }
        let now = self.now
        let journal = state.doseReportJournal
        let news = checked.filter { journal.isNews($0.event) }
        let records = source == .live ? [:] : journalRecords(for: news.map(\.event.raw))
        let newsRaws = Set(news.map(\.event.raw))

        for (event, repair) in checked {
            let entry = state.doseReportJournal.record(event, source: source, records: records[event.raw] ?? [], repair: repair, at: now)
            if newsRaws.contains(event.raw), source != .live || repair != nil {
                logger.info("Reported \(entry.summary)")
            }
        }
    }

    /// The session store's records of each history identity, dated as a pass dates them now.
    func journalRecords(for raws: [Data]) -> [Data: [DoseReportJournal.Record]] {
        guard let serial = historyLogStoreSerial, let range = reportableHistoryRange else { return [:] }
        let identities = raws.compactMap { raw in
            HistoryLogSyncIdentifier.decode(raw).flatMap { $0.pumpSerial == serial ? (raw, $0.scheme, $0.identifier) : nil }
        }
        guard !identities.isEmpty else { return [:] }

        var types = Set(HistoryTimestampReconciler.clockHistoryTypes)
        var sequenceNums: [UInt32] = []
        for (_, scheme, identifier) in identities {
            switch scheme {
            case .bolus: types.formUnion([BolusActivatedHistoryLog.typeId, BolusCompletedHistoryLog.typeId])
            case .extendedBolus: types.formUnion([BolexActivatedHistoryLog.typeId, BolexCompletedHistoryLog.typeId])
            case .tempRate, .tempRatePart: types.formUnion([TempRateActivatedHistoryLog.typeId, TempRateCompletedHistoryLog.typeId])
            case .logSequence where range.contains(identifier): sequenceNums.append(identifier)
            case .logSequence: continue
            }
        }
        let logs: [HistoryLog]
        do {
            var stored = try historyLogStore.logs(pumpSerial: serial.rawValue, ofTypes: Array(types), in: range)
            for sequenceNum in sequenceNums {
                stored += try historyLogStore.logs(pumpSerial: serial.rawValue, in: sequenceNum ... sequenceNum)
            }
            var seen = Set<UInt32>()
            logs = stored.sorted { $0.sequenceNum < $1.sequenceNum }.filter { seen.insert($0.sequenceNum).inserted }.map { $0.parsed() }
        } catch {
            logger.error("Could not read the history log store for the dose report journal: \(error)")
            return [:]
        }
        let dates = historyRecordDates(logs)

        var records: [Data: [DoseReportJournal.Record]] = [:]
        for (raw, scheme, identifier) in identities {
            let matching = dates.logs.filter { Self.isRecord($0, of: scheme, identifier: identifier) }
            if !matching.isEmpty {
                records[raw] = matching.map(dates.journalRecord)
            }
        }
        return records
    }

    private static func isRecord(_ log: HistoryLog, of scheme: HistoryLogSyncIdentifier.Scheme, identifier: UInt32) -> Bool {
        switch (scheme, log) {
        case let (.bolus, log as BolusActivatedHistoryLog): return log.bolusId == Int(identifier)
        case let (.bolus, log as BolusCompletedHistoryLog): return log.bolusId == Int(identifier)
        case let (.extendedBolus, log as BolexActivatedHistoryLog): return log.bolusId == Int(identifier)
        case let (.extendedBolus, log as BolexCompletedHistoryLog): return log.bolusId == Int(identifier)
        case let (.tempRate, log as TempRateActivatedHistoryLog): return log.tempRateId == Int(identifier)
        case let (.tempRate, log as TempRateCompletedHistoryLog): return log.tempRateId == Int(identifier)
        case let (.tempRatePart, log as TempRateActivatedHistoryLog): return log.tempRateId == Int(identifier & 0xFFFF)
        case let (.tempRatePart, log as TempRateCompletedHistoryLog): return log.tempRateId == Int(identifier & 0xFFFF)
        case (.logSequence, _): return log.sequenceNum == identifier
        default: return false
        }
    }
}
