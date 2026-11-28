import LoopKit
@testable import TandemKit
import XCTest

@available(macOS 13.0, iOS 14.0, *) final class DoseReportJournalTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let serial = HistoryLogSyncIdentifier.PumpSerial(123_456)!

    private func bolus(_ bolusId: Int, at start: Date, isMutable: Bool = false) -> NewPumpEvent {
        let raw = HistoryLogSyncIdentifier.bolus(pumpSerial: serial, bolusId: bolusId)
        let dose = DoseEntry(
            type: .bolus,
            startDate: start,
            endDate: start.addingTimeInterval(60),
            value: 1,
            unit: .units,
            decisionId: nil,
            deliveredUnits: isMutable ? nil : 1,
            insulinType: .novolog,
            isMutable: isMutable
        )
        return NewPumpEvent(date: start, dose: dose, raw: raw, title: "Bolus", type: .bolus)
    }

    private let record = DoseReportJournal.Record(
        sequenceNum: 2_972_441,
        type: "BolusCompleted",
        pumpTimeSec: 577_000_000,
        date: Date(timeIntervalSinceReferenceDate: 790_000_000),
        dating: .anchor(sequenceNum: 2_973_908, clockChangeSec: 217_067_769)
    )

    func testAReSentDoseKeepsItsFirstSourceAndCountsTheReport() throws {
        var journal = DoseReportJournal()
        journal.record(bolus(1, at: now, isMutable: true), source: .live, at: now)
        journal.record(bolus(1, at: now, isMutable: true), source: .historyPass, at: now.addingTimeInterval(60))

        let entry = try XCTUnwrap(journal.entry(raw: bolus(1, at: now).raw))
        XCTAssertEqual(journal.entries.count, 1)
        XCTAssertEqual(entry.source, .live)
        XCTAssertEqual(entry.reportCount, 2)
        XCTAssertEqual(entry.lastReportedAt, now.addingTimeInterval(60))
        XCTAssertNil(entry.finalizedBy)
    }

    func testADoseFirstSentMutableNamesTheSourceThatFinishedIt() throws {
        var journal = DoseReportJournal()
        journal.record(bolus(2, at: now, isMutable: true), source: .live, at: now)
        journal.record(bolus(2, at: now), source: .historyPass, records: [record], at: now.addingTimeInterval(60))
        journal.record(bolus(2, at: now), source: .deletion, at: now.addingTimeInterval(120))

        let entry = try XCTUnwrap(journal.entry(raw: bolus(2, at: now).raw))
        XCTAssertEqual(entry.finalizedBy, .historyPass)
        XCTAssertEqual(entry.records, [record], "a report with no records keeps the ones journaled")
        XCTAssertFalse(entry.lastSent.isMutable)
        XCTAssertTrue(entry.firstSent.isMutable)
    }

    func testOnlyAChangeInWhatWasSentIsNews() {
        var journal = DoseReportJournal()
        XCTAssertTrue(journal.isNews(bolus(3, at: now, isMutable: true)))
        journal.record(bolus(3, at: now, isMutable: true), source: .live, at: now)

        XCTAssertFalse(journal.isNews(bolus(3, at: now, isMutable: true)))
        XCTAssertTrue(journal.isNews(bolus(3, at: now)))
        XCTAssertTrue(journal.isNews(bolus(3, at: now.addingTimeInterval(1), isMutable: true)))
    }

    func testRepairsAreKeptLatestLast() throws {
        var journal = DoseReportJournal()
        for index in 1 ... 5 {
            journal.record(bolus(4, at: now), source: .historyPass, repair: "repair \(index)", at: now)
        }

        XCTAssertEqual(try XCTUnwrap(journal.entries.first).repairs, ["repair 3", "repair 4", "repair 5"])
    }

    func testEntriesPastTheRetentionOrTheLimitAreDropped() {
        var journal = DoseReportJournal()
        journal.record(bolus(5, at: now), source: .live, at: now)
        for index in 0 ..< DoseReportJournal.limit {
            journal.record(bolus(1000 + index, at: now), source: .live, at: now.addingTimeInterval(DoseReportJournal.retention + 1))
        }

        XCTAssertEqual(journal.entries.count, DoseReportJournal.limit)
        XCTAssertNil(journal.entry(raw: bolus(5, at: now).raw))
    }

    func testPastTheLimitTheOldestLiveReportsGoFirst() {
        var journal = DoseReportJournal()
        journal.record(bolus(8, at: now), source: .live, at: now)
        journal.record(bolus(9, at: now), source: .historyPass, at: now)
        for index in 0 ..< DoseReportJournal.limit - 1 {
            journal.record(bolus(1000 + index, at: now), source: .live, at: now)
        }

        XCTAssertEqual(journal.entries.count, DoseReportJournal.limit)
        XCTAssertNil(journal.entry(raw: bolus(8, at: now).raw))
        XCTAssertNotNil(journal.entry(raw: bolus(9, at: now).raw))
    }

    func testTheJournalSurvivesItsRawValue() {
        var journal = DoseReportJournal()
        journal.record(bolus(6, at: now, isMutable: true), source: .setupLoad, records: [record], repair: "starts ahead", at: now)
        journal.record(bolus(6, at: now), source: .historyPass, at: now)

        XCTAssertEqual(DoseReportJournal(rawValue: journal.rawValue), journal)

        var state = TandemPumpManagerState(rawValue: [:])
        state.doseReportJournal = journal
        XCTAssertEqual(TandemPumpManagerState(rawValue: state.rawValue).doseReportJournal, journal)
    }

    func testTheSummaryNamesTheRecordsAndHowTheyWereDatedButNotThePumpSerial() throws {
        var journal = DoseReportJournal()
        let entry = journal.record(bolus(15410, at: now), source: .historyPass, records: [record], at: now)

        XCTAssertTrue(entry.summary.hasPrefix("bolus 15410, historyPass"), entry.summary)
        XCTAssertTrue(entry.summary.contains("BolusCompleted #2972441"), entry.summary)
        XCTAssertTrue(entry.summary.contains("by the clock read at #2973908 across 217067769 s of clock changes"), entry.summary)
        XCTAssertFalse(entry.summary.contains("123456"), entry.summary)
    }

    func testTheManagerJournalsWhatHostDoseDatesRepaired() throws {
        let clock = ManualClock(now)
        let manager = TandemPumpManager(state: TandemPumpManagerState(rawValue: [:]), bluetooth: StubPumpBluetooth(), clock: clock)
        let delegate = MockPumpManagerDelegate()
        let queue = DispatchQueue(label: "dose-report-journal-test")
        manager.pumpManagerDelegate = delegate
        manager.delegateQueue = queue
        queue.sync {}

        let ahead = bolus(7, at: now.addingTimeInterval(.hours(2)))
        manager.emitPumpEvents([ahead], replacePendingEvents: false)
        queue.sync {}

        let entry = try XCTUnwrap(manager.state.doseReportJournal.entry(raw: ahead.raw))
        XCTAssertEqual(entry.source, .live)
        XCTAssertEqual(entry.lastSent.start, now, "what the host was sent, not what was asked")
        XCTAssertEqual(entry.repairs.count, 1)
        XCTAssertTrue(entry.repairs[0].contains("ahead of the phone"), entry.repairs[0])
    }
}
