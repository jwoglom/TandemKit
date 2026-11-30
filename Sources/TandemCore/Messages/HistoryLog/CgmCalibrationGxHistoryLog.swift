import Foundation

/// History log entry for GX CGM calibration value.
public class CgmCalibrationGxHistoryLog: HistoryLog {
    public static let typeId = 210

    public let value: UInt32

    public required init(cargo: Data) {
        value = Bytes.readUint32(cargo, 10)
        super.init(cargo: cargo)
    }

    public init(pumpTimeSec: UInt32, sequenceNum: UInt32, value: UInt32) {
        let payload = CgmCalibrationGxHistoryLog.buildCargo(pumpTimeSec: pumpTimeSec, sequenceNum: sequenceNum, value: value)
        self.value = value
        super.init(cargo: payload)
    }

    public static func buildCargo(pumpTimeSec: UInt32, sequenceNum: UInt32, value: UInt32) -> Data {
        HistoryLog.fillCargo(
            Bytes.combine(
                HistoryLog.typeIdBytes(typeId),
                Bytes.toUint32(pumpTimeSec),
                Bytes.toUint32(sequenceNum),
                Bytes.toUint32(value)
            )
        )
    }

    override public var description: String {
        "CgmCalibrationGxHistoryLog(cargo=\(cargo.hexadecimalString), value=\(value))"
    }
}
