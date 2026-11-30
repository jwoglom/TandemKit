@testable import TandemKit
import XCTest

final class HistoryLogParserUnknownTypeIdTests: XCTestCase {
    /// Captured typeIds with no parser, each beside the record sharing its low byte. pumpX2 retried an unknown typeId as
    /// its low byte (then that byte, sign-extended, plus 512) and decoded these as that record.
    private let lowByteNamesakes: [(typeId: Int, namesake: Int)] = [
        (134, CgmStartSensorReqG7HistoryLog.typeId),
        (149, CgmStopSessionFsl2HistoryLog.typeId),
        (183, CgmBleCalibrationEvtG7HistoryLog.typeId),
        (193, SoftwareIdHistoryLog.typeId),
        (258, TempRateActivatedHistoryLog.typeId),
        (259, BasalRateChangeHistoryLog.typeId),
        (262, MalfunctionHistoryLog.typeId),
        (263, MalfunctionAckHistoryLog.typeId),
        (264, AlarmAckHistoryLog.typeId),
        (282, AlertClearedHistoryLog.typeId),
        (285, ReminderDismissedHistoryLog.typeId),
        (289, CartridgeFilledHistoryLog.typeId),
        (304, CarbEnteredHistoryLog.typeId),
        (311, BolusActivatedHistoryLog.typeId),
        (316, DataLogCorruptionHistoryLog.typeId),
        (317, CannulaFilledHistoryLog.typeId),
        (329, ParamChangePumpSettingsHistoryLog.typeId),
        (352, ParamChangeReminderHistoryLog.typeId),
        (353, ParamChangeRemSettingsHistoryLog.typeId)
    ]

    func testTypeIdWithoutARecordParsesAsUnknownNotAsItsLowByteNamesake() {
        for (typeId, namesake) in lowByteNamesakes {
            XCTAssertNotEqual(typeId, namesake)
            XCTAssertEqual(typeId & 0xFF, namesake & 0xFF)

            for headerHighNibble in 0 ..< 2 {
                let raw = HistoryLog.fillCargo(Bytes.combine(
                    HistoryLog.typeIdBytes(typeId, headerHighNibble),
                    Bytes.toUint32(500_000_000),
                    Bytes.toUint32(100_000 + UInt32(typeId))
                ))

                let parsed = HistoryLogParser.parse(raw)

                XCTAssertTrue(
                    type(of: parsed) == UnknownHistoryLog.self,
                    "typeId \(typeId) parsed as \(type(of: parsed))"
                )
                XCTAssertEqual(typeId, parsed.typeId)
                XCTAssertEqual(raw, parsed.cargo)
            }
        }
    }
}
