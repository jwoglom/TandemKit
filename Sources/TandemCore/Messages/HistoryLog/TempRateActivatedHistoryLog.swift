//
//  TempRateActivatedHistoryLog.swift
//  TandemKit
//
//  Created by OpenAI's ChatGPT.
//  Migrated from PumpX2's TempRateActivatedHistoryLog.
//  https://github.com/jwoglom/pumpX2/blob/main/messages/src/main/java/com/jwoglom/pumpx2/pump/messages/response/historyLog/TempRateActivatedHistoryLog.java
//
import Foundation

/// History log entry for activation of a temporary basal rate.
public class TempRateActivatedHistoryLog: HistoryLog {
    public static let typeId = 2

    public let percent: Float
    public let durationMilliseconds: Float
    /// Always 2 on real pumps; meaning unknown.
    public let unknown18: Int
    public let tempRateId: Int
    /// A float of unknown meaning, nonzero on most real records.
    public let unknown22: Float

    public required init(cargo: Data) {
        percent = Bytes.readFloat(cargo, 10)
        durationMilliseconds = Bytes.readFloat(cargo, 14)
        unknown18 = Bytes.readShort(cargo, 18)
        tempRateId = Bytes.readShort(cargo, 20)
        unknown22 = Bytes.readFloat(cargo, 22)
        super.init(cargo: cargo)
    }

    public init(
        pumpTimeSec: UInt32,
        sequenceNum: UInt32,
        percent: Float,
        durationMilliseconds: Float,
        unknown18: Int = 0,
        tempRateId: Int,
        unknown22: Float = 0
    ) {
        let payload = TempRateActivatedHistoryLog.buildCargo(
            pumpTimeSec: pumpTimeSec,
            sequenceNum: sequenceNum,
            percent: percent,
            durationMilliseconds: durationMilliseconds,
            unknown18: unknown18,
            tempRateId: tempRateId,
            unknown22: unknown22
        )
        self.percent = percent
        self.durationMilliseconds = durationMilliseconds
        self.unknown18 = unknown18
        self.tempRateId = tempRateId
        self.unknown22 = unknown22
        super.init(cargo: payload)
    }

    public static func buildCargo(
        pumpTimeSec: UInt32,
        sequenceNum: UInt32,
        percent: Float,
        durationMilliseconds: Float,
        unknown18: Int = 0,
        tempRateId: Int,
        unknown22: Float = 0
    ) -> Data {
        HistoryLog.fillCargo(
            Bytes.combine(
                HistoryLog.typeIdBytes(typeId),
                Bytes.toUint32(pumpTimeSec),
                Bytes.toUint32(sequenceNum),
                Bytes.toFloat(percent),
                Bytes.toFloat(durationMilliseconds),
                Bytes.firstTwoBytesLittleEndian(unknown18),
                Bytes.firstTwoBytesLittleEndian(tempRateId),
                Bytes.toFloat(unknown22)
            )
        )
    }

    override public var description: String {
        "TempRateActivatedHistoryLog(cargo=\(cargo.hexadecimalString), percent=\(percent), durationMilliseconds=\(durationMilliseconds), unknown18=\(unknown18), tempRateId=\(tempRateId), unknown22=\(unknown22))"
    }
}
