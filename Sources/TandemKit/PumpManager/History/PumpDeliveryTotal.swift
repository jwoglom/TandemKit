import Foundation

/// What the pump's history log shows delivered since this manager began counting: each `BolusCompleted` and
/// `BolexCompleted` at its `insulinDelivered`, and each `BasalDelivery` cycle at its `commandedRate`. Fills are
/// not delivery. Counted by sequence number and the pump's own seconds, so no clock reading can misdate it.
public struct PumpDeliveryTotal: Equatable, RawRepresentable {
    public typealias RawValue = [String: Any]

    static let recentBolusLimit = 8

    public var pumpSerial: UInt32
    /// Every record through it is counted.
    public var throughSequenceNum: UInt32
    public var bolusMilliunits: Int64
    /// Milliunits per hour times seconds: a cycle's share of an hour is no whole number of milliunits.
    public var basalMilliunitSeconds: Int64
    /// Phone time of the read of the pump's newest record the count is complete to.
    public var readAt: Date
    /// The pump's clock at `readAt`. Without one the cycle in progress then counts whole.
    var readPumpTimeSec: UInt32?
    /// The last cycle, counted whole in `basalMilliunitSeconds` until a later record shows the pump cut it short.
    var openCycle: OpenCycle?
    /// The last boluses counted, so one still held as under way is not counted twice.
    var recentBolusIds: [Int] = []

    struct OpenCycle: Equatable {
        var pumpTimeSec: UInt32
        /// Milliunits per hour.
        var commandedRate: Int
    }

    init(pumpSerial: UInt32, startingAfter sequenceNum: UInt32, readAt: Date) {
        self.pumpSerial = pumpSerial
        throughSequenceNum = sequenceNum
        bolusMilliunits = 0
        basalMilliunitSeconds = 0
        self.readAt = readAt
    }

    /// As of `readAt`: the cycle in progress then counts only the seconds it had run.
    public var units: Double {
        let stillToRun = openCycle.flatMap { open in readPumpTimeSec.map { Self.unrun(open, at: $0) } } ?? 0
        return Double(bolusMilliunits) / 1000 + Double(basalMilliunitSeconds - stillToRun) / (1000 * TimeInterval.hours(1))
    }

    mutating func markRead(at date: Date, pumpTimeSec: UInt32?) {
        readAt = date
        readPumpTimeSec = pumpTimeSec
    }

    func hasCounted(bolusId: Int) -> Bool {
        recentBolusIds.contains(bolusId)
    }

    /// Records at or below `throughSequenceNum` are skipped, so a pass may hand over more than is new.
    mutating func count(_ logs: [HistoryLog]) {
        for log in logs.sorted(by: { $0.sequenceNum < $1.sequenceNum }) where log.sequenceNum > throughSequenceNum {
            switch log {
            case let bolus as BolusCompletedHistoryLog:
                countBolus(bolus.bolusId, units: bolus.insulinDelivered)
            case let bolex as BolexCompletedHistoryLog:
                countBolus(bolex.bolusId, units: bolex.insulinDelivered)
            case let cycle as BasalDeliveryHistoryLog:
                closeCycle(at: cycle.pumpTimeSec)
                let rate = cycle.commandedRate == PumpBasalTimeline.notAvailable ? 0 : cycle.commandedRate
                basalMilliunitSeconds += Int64(rate) * Int64(PumpBasalTimeline.cycle)
                openCycle = OpenCycle(pumpTimeSec: cycle.pumpTimeSec, commandedRate: rate)
            case is PumpingSuspendedHistoryLog:
                closeCycle(at: log.pumpTimeSec)
            default:
                break
            }
            throughSequenceNum = log.sequenceNum
        }
    }

    private mutating func countBolus(_ bolusId: Int, units: Float) {
        bolusMilliunits += Int64(TandemPumpCapabilities.milliunits(Double(units)))
        recentBolusIds = Array((recentBolusIds + [bolusId]).suffix(Self.recentBolusLimit))
    }

    private mutating func closeCycle(at pumpTimeSec: UInt32) {
        defer { openCycle = nil }
        guard let open = openCycle else { return }
        basalMilliunitSeconds -= Self.unrun(open, at: pumpTimeSec)
    }

    /// Milliunits per hour times the seconds of `open` not run by `pumpTimeSec`. A clock set inside the cycle
    /// reads as a negative or a long one, and the cycle stays whole.
    private static func unrun(_ open: OpenCycle, at pumpTimeSec: UInt32) -> Int64 {
        let elapsed = Int64(pumpTimeSec) - Int64(open.pumpTimeSec)
        let cycle = Int64(PumpBasalTimeline.cycle)
        return elapsed >= 0 && elapsed < cycle ? Int64(open.commandedRate) * (cycle - elapsed) : 0
    }

    // MARK: - RawRepresentable

    public init?(rawValue: RawValue) {
        guard let pumpSerial = (rawValue["pumpSerial"] as? NSNumber)?.uint32Value,
              let through = (rawValue["throughSequenceNum"] as? NSNumber)?.uint32Value,
              let bolus = (rawValue["bolusMilliunits"] as? NSNumber)?.int64Value,
              let basal = (rawValue["basalMilliunitSeconds"] as? NSNumber)?.int64Value,
              let readAt = rawValue["readAt"] as? Date
        else {
            return nil
        }
        self.pumpSerial = pumpSerial
        throughSequenceNum = through
        bolusMilliunits = bolus
        basalMilliunitSeconds = basal
        self.readAt = readAt
        readPumpTimeSec = (rawValue["readPumpTimeSec"] as? NSNumber)?.uint32Value
        if let time = (rawValue["openCycleTime"] as? NSNumber)?.uint32Value, let rate = rawValue["openCycleRate"] as? Int {
            openCycle = OpenCycle(pumpTimeSec: time, commandedRate: rate)
        }
        recentBolusIds = rawValue["recentBolusIds"] as? [Int] ?? []
    }

    public var rawValue: RawValue {
        var raw: RawValue = [
            "pumpSerial": NSNumber(value: pumpSerial),
            "throughSequenceNum": NSNumber(value: throughSequenceNum),
            "bolusMilliunits": NSNumber(value: bolusMilliunits),
            "basalMilliunitSeconds": NSNumber(value: basalMilliunitSeconds),
            "readAt": readAt,
            "recentBolusIds": recentBolusIds
        ]
        if let readPumpTimeSec {
            raw["readPumpTimeSec"] = NSNumber(value: readPumpTimeSec)
        }
        if let openCycle {
            raw["openCycleTime"] = NSNumber(value: openCycle.pumpTimeSec)
            raw["openCycleRate"] = openCycle.commandedRate
        }
        return raw
    }
}
