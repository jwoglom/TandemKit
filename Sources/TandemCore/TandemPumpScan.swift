import CoreBluetooth

public struct TandemPumpScan {
    public let bleIdentifier: String
    public let name: String
    public let peripheral: CBPeripheral
    public let advertisementData: [String: Any]?

    /// A simulator says so in its name, in either spelling: the unified pump simulator, fronting
    /// faketandem over CoreBluetooth, advertises `Tandem Mobi Simulator 123`. A pump's name is its
    /// model and serial.
    public static func isSimulatorName(_ name: String) -> Bool {
        name.contains("SIM") || name.range(of: "simulator", options: .caseInsensitive) != nil
    }

    /// The last byte of a pump's manufacturer data once it shows its pairing code.
    public static let codePairingStep: UInt8 = 0x12

    /// The advertised name comes first: for a Mac it has connected to before, CoreBluetooth names the
    /// peripheral by the Mac's own.
    public var advertisedName: String {
        advertisementData?[CBAdvertisementDataLocalNameKey] as? String ?? name
    }

    /// The pairing step an advert carries: the last byte of a pump's manufacturer data. The unified pump
    /// simulator, a CoreBluetooth peripheral fronting faketandem, cannot advertise any, so it is known by
    /// its name; its pairing state is set on the simulator, so it is taken as ready for the code.
    public static func pairingStep(name: String, advertisementData: [String: Any]?) -> UInt8? {
        if isSimulatorName(advertisementData?[CBAdvertisementDataLocalNameKey] as? String ?? name) {
            return codePairingStep
        }
        return (advertisementData?[CBAdvertisementDataManufacturerDataKey] as? Data)?.last
    }

    public var pairingStep: UInt8? {
        Self.pairingStep(name: name, advertisementData: advertisementData)
    }
}
