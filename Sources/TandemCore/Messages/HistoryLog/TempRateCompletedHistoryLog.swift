//
//  TempRateCompletedHistoryLog.swift
//  TandemKit
//
//  Created by OpenAI's ChatGPT.
//  Migrated from PumpX2's TempRateCompletedHistoryLog.
//  https://github.com/jwoglom/pumpX2/blob/main/messages/src/main/java/com/jwoglom/pumpx2/pump/messages/response/historyLog/TempRateCompletedHistoryLog.java
//
import Foundation

/// History log entry for completion of a temporary basal rate.
public class TempRateCompletedHistoryLog: HistoryLog {
    public static let typeId = 15

    /// 8 when stopped over Bluetooth and 3 when the temp rate ran its full duration on the
    /// records seen so far; the meaning of each value is inferred, not confirmed.
    public let stopReason: Int
    public let tempRateId: Int
    public let timeLeft: UInt32

    public required init(cargo: Data) {
        stopReason = Bytes.readShort(cargo, 10)
        tempRateId = Bytes.readShort(cargo, 12)
        timeLeft = Bytes.readUint32(cargo, 14)
        super.init(cargo: cargo)
    }

    public init(pumpTimeSec: UInt32, sequenceNum: UInt32, stopReason: Int = 0, tempRateId: Int, timeLeft: UInt32) {
        let payload = TempRateCompletedHistoryLog.buildCargo(
            pumpTimeSec: pumpTimeSec,
            sequenceNum: sequenceNum,
            stopReason: stopReason,
            tempRateId: tempRateId,
            timeLeft: timeLeft
        )
        self.stopReason = stopReason
        self.tempRateId = tempRateId
        self.timeLeft = timeLeft
        super.init(cargo: payload)
    }

    public static func buildCargo(
        pumpTimeSec: UInt32,
        sequenceNum: UInt32,
        stopReason: Int = 0,
        tempRateId: Int,
        timeLeft: UInt32
    ) -> Data {
        HistoryLog.fillCargo(
            Bytes.combine(
                HistoryLog.typeIdBytes(typeId),
                Bytes.toUint32(pumpTimeSec),
                Bytes.toUint32(sequenceNum),
                Bytes.firstTwoBytesLittleEndian(stopReason),
                Bytes.firstTwoBytesLittleEndian(tempRateId),
                Bytes.toUint32(timeLeft)
            )
        )
    }

    override public var description: String {
        "TempRateCompletedHistoryLog(cargo=\(cargo.hexadecimalString), stopReason=\(stopReason), tempRateId=\(tempRateId), timeLeft=\(timeLeft))"
    }
}
