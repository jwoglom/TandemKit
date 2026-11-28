import Foundation
import LoopKit

/// Every event reported to the host, by `raw`: who reported it, what it was sent as, and the pump records
/// and clock reading a history report was dated from. Neither host keeps a dose's `description`, and Trio
/// keeps no `title` for one, so this is the only record of where a dose the host holds came from.
public struct DoseReportJournal: Equatable {
    public enum Source: String, Codable, Equatable {
        /// A command, a status read or a change found at detection.
        case live
        case historyPass
        /// A history pass while setup's history load runs.
        case setupLoad
        case deletion
    }

    /// How a history record's phone date was worked out (`HistoryRecordDates`).
    public enum Dating: Equatable, Codable {
        /// By its age on the pump's clock at that anchor's reading, across `clockChangeSec` of the pump's own
        /// `TimeChanged`/`DateChange` records between the two.
        case anchor(sequenceNum: UInt32, clockChangeSec: Int)
        /// With no anchor: its stamp carried across `clockChangeSec`, less the pump clock offset then.
        case clockOffset(offsetSec: Double, clockChangeSec: Int)
        case held
    }

    public struct Record: Equatable, Codable {
        public let sequenceNum: UInt32
        public let type: String
        /// Seconds since 2008-01-01 on whatever clock the pump ran when it wrote the record.
        public let pumpTimeSec: UInt32
        public let date: Date?
        public let dating: Dating?

        public init(sequenceNum: UInt32, type: String, pumpTimeSec: UInt32, date: Date?, dating: Dating?) {
            self.sequenceNum = sequenceNum
            self.type = type
            self.pumpTimeSec = pumpTimeSec
            self.date = date
            self.dating = dating
        }
    }

    /// One event as it went to the host, after `HostDoseDates`.
    public struct Sent: Equatable, Codable {
        public let kind: String
        public let start: Date
        public let end: Date
        /// Delivered if known, otherwise programmed; U/hr for a temp basal.
        public let amount: Double?
        public let isMutable: Bool

        init(_ event: NewPumpEvent) {
            let dose = event.dose
            kind = event.type.map { String(describing: $0) } ?? dose.map { String(describing: $0.type) } ?? event.title
            start = dose?.startDate ?? event.date
            end = dose?.endDate ?? event.date
            if let dose {
                amount = dose.type == .tempBasal || dose.type == .basal ? dose.unitsPerHour : dose.deliveredUnits ?? dose.programmedUnits
            } else {
                amount = nil
            }
            isMutable = dose?.isMutable ?? false
        }
    }

    public struct Entry: Equatable, Codable {
        public let raw: Data
        public let source: Source
        public let firstReportedAt: Date
        public var lastReportedAt: Date
        public var reportCount: Int
        public let firstSent: Sent
        public var lastSent: Sent
        /// The source of the report that first sent it finished, when an earlier one sent it mutable.
        public var finalizedBy: Source?
        public var records: [Record]
        /// What `HostDoseDates` changed before it went out, the latest last.
        public var repairs: [String]
    }

    /// Hosts save the whole state on every update, so this stays under about 150 kB. Past it the live path's
    /// oldest go first: it sends a temp basal every loop, and it logs its own.
    static let limit = 300
    static let retention: TimeInterval = BolusReportLedger.retention
    static let repairLimit = 3

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func entry(raw: Data) -> Entry? {
        entries.last { $0.raw == raw }
    }

    /// Whether a report of `event` would add to what the journal says of it, so its records are worth looking up.
    public func isNews(_ event: NewPumpEvent) -> Bool {
        guard let entry = entry(raw: event.raw) else { return true }
        let sent = Sent(event)
        return sent.isMutable != entry.lastSent.isMutable || sent.start != entry.lastSent.start || sent.end != entry.lastSent.end
    }

    /// - Parameter records: Empty keeps the records already journaled.
    @discardableResult
    public mutating func record(_ event: NewPumpEvent, source: Source, records: [Record] = [], repair: String? = nil, at now: Date) -> Entry {
        let sent = Sent(event)
        var entry: Entry
        if let index = entries.lastIndex(where: { $0.raw == event.raw }) {
            entry = entries.remove(at: index)
            if entry.lastSent.isMutable, !sent.isMutable, entry.finalizedBy == nil {
                entry.finalizedBy = source
            }
            entry.lastReportedAt = now
            entry.reportCount += 1
            entry.lastSent = sent
            if !records.isEmpty {
                entry.records = records
            }
        } else {
            entry = Entry(
                raw: event.raw,
                source: source,
                firstReportedAt: now,
                lastReportedAt: now,
                reportCount: 1,
                firstSent: sent,
                lastSent: sent,
                finalizedBy: nil,
                records: records,
                repairs: []
            )
        }
        if let repair {
            entry.repairs = Array((entry.repairs + [repair]).suffix(Self.repairLimit))
        }
        entries.append(entry)
        prune(now: now)
        return entry
    }

    public mutating func prune(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.lastReportedAt) > Self.retention }
        var excess = entries.count - Self.limit
        guard excess > 0 else { return }
        entries.removeAll { entry in
            guard excess > 0, entry.source == .live else { return false }
            excess -= 1
            return true
        }
        if excess > 0 {
            entries.removeFirst(excess)
        }
    }
}

extension DoseReportJournal: RawRepresentable {
    public typealias RawValue = Data

    // Not the `RawRepresentable` default, which would compare encodings.
    public static func == (lhs: DoseReportJournal, rhs: DoseReportJournal) -> Bool {
        lhs.entries == rhs.entries
    }

    public init?(rawValue: Data) {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: rawValue) else {
            return nil
        }
        self.init(entries: entries)
    }

    public var rawValue: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(entries)) ?? Data()
    }
}

extension DoseReportJournal.Entry {
    /// Scheme and id, without the pump serial `raw` carries.
    public var identity: String {
        guard let decoded = HistoryLogSyncIdentifier.decode(raw) else {
            return "raw \(raw.hexadecimalString)"
        }
        switch decoded.scheme {
        case .tempRatePart:
            return "tempRatePart \(decoded.identifier & 0xFFFF).\(decoded.identifier >> 16)"
        case .bolus, .tempRate, .logSequence, .extendedBolus:
            return "\(decoded.scheme) \(decoded.identifier)"
        }
    }

    public var summary: String {
        var line = "\(identity), \(source)"
        line += ", \(lastSent.kind) \(lastSent.start)"
        if lastSent.end != lastSent.start { line += " to \(lastSent.end)" }
        if let amount = lastSent.amount { line += ", \(amount)" }
        line += lastSent.isMutable ? ", mutable" : ", finished"
        if let finalizedBy, finalizedBy != source { line += " by \(finalizedBy)" }
        line += "; first sent at \(firstReportedAt)"
        if firstSent.start != lastSent.start { line += " as starting \(firstSent.start)" }
        if reportCount > 1 { line += ", sent \(reportCount) times to \(lastReportedAt)" }
        if !records.isEmpty { line += "; from " + records.map(\.summary).joined(separator: ", ") }
        if !repairs.isEmpty { line += "; repaired: " + repairs.joined(separator: "; ") }
        return line
    }
}

extension DoseReportJournal.Record {
    var summary: String {
        let stamp = Dates.fromJan12008EpochSecondsToDate(TimeInterval(pumpTimeSec))
        var line = "\(type) #\(sequenceNum) stamped \(stamp)"
        switch dating {
        case let .anchor(sequenceNum, clockChangeSec)?:
            line += " dated \(date.map { "\($0)" } ?? "nil") by the clock read at #\(sequenceNum)"
            if clockChangeSec != 0 { line += " across \(clockChangeSec) s of clock changes" }
        case let .clockOffset(offsetSec, clockChangeSec)?:
            line += " dated \(date.map { "\($0)" } ?? "nil") by the pump clock offset \(offsetSec) s"
            if clockChangeSec != 0 { line += " across \(clockChangeSec) s of clock changes" }
        case .held?:
            line += " held"
        case nil:
            line += " undatable"
        }
        return line
    }
}
