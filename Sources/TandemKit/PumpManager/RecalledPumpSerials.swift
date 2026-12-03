import Foundation

/// The serial numbers in `fda_recalled_devices.tsv`, the device list of the FDA's Class 1 recall of
/// Tandem Mobi pumps.
public struct RecalledPumpSerials {
    public static let nextStepsURL =
        URL(string: "https://www.fda.gov/medical-devices/medical-device-recalls-and-early-alerts/insulin-pump-recall-tandem-diabetes-removes-tandem-mobi-insulin-pumps")!

    static let resourceName = "fda_recalled_devices"
    static let resourceExtension = "tsv"

    private static let logger = TandemLogger(category: "RecalledPumpSerials")

    let serials: Set<UInt32>

    /// The serial is the first column, under a header row. The FDA's file has CRLF line ends and
    /// non-breaking spaces in its other columns.
    public init(tsv: String) {
        serials = Set(
            tsv.split(whereSeparator: \.isNewline)
                .dropFirst()
                .compactMap { line in
                    line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).first
                        .flatMap { UInt32($0.trimmingCharacters(in: .whitespaces)) }
                }
        )
    }

    public func contains(_ serial: UInt32) -> Bool {
        serials.contains(serial)
    }

    static var bundledFileURL: URL? {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: TandemPumpManager.self)
        #endif
        return bundle.url(forResource: resourceName, withExtension: resourceExtension)
    }

    /// Empty, with an error logged, if the file is missing from the bundle, so the check passes
    /// every pump; the tests load it to keep that from shipping.
    public static let bundled: RecalledPumpSerials = {
        guard let url = bundledFileURL, let tsv = try? String(contentsOf: url, encoding: .utf8) else {
            logger.error("\(resourceName).\(resourceExtension) is missing from the bundle; no pump is checked against the FDA recall")
            assertionFailure("\(resourceName).\(resourceExtension) is missing from the bundle")
            return RecalledPumpSerials(tsv: "")
        }
        return RecalledPumpSerials(tsv: tsv)
    }()
}
