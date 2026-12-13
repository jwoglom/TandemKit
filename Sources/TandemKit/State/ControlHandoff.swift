import Foundation

/// Which controller the pump is with. A Mobi keeps one pairing key and one link, so another controller
/// takes the pump by pairing, which ends this one's key.
public enum ControlHandoff: Equatable, RawRepresentable {
    case holding
    case released(at: Date)
    /// Connecting with the key held: the pump still takes it if no other controller paired since the release.
    case taking(since: Date)
    /// The pump holds another controller's key, or none from this one: only a pairing code takes it.
    case needsPairing(since: Date)

    public typealias RawValue = [String: Any]

    public init?(rawValue: RawValue) {
        let date = (rawValue["date"] as? TimeInterval).map(Date.init(timeIntervalSinceReferenceDate:))
        switch (rawValue["state"] as? String, date) {
        case ("holding", _): self = .holding
        case let ("released", date?): self = .released(at: date)
        case let ("taking", date?): self = .taking(since: date)
        case let ("needsPairing", date?): self = .needsPairing(since: date)
        default: return nil
        }
    }

    public var rawValue: RawValue {
        switch self {
        case .holding: return ["state": "holding"]
        case let .released(at): return ["state": "released", "date": at.timeIntervalSinceReferenceDate]
        case let .taking(since): return ["state": "taking", "date": since.timeIntervalSinceReferenceDate]
        case let .needsPairing(since): return ["state": "needsPairing", "date": since.timeIntervalSinceReferenceDate]
        }
    }

    public var isHolding: Bool {
        self == .holding
    }

    public var isReleased: Bool {
        if case .released = self { return true }
        return false
    }

    public var needsPairing: Bool {
        if case .needsPairing = self { return true }
        return false
    }

    public var isTaking: Bool {
        if case .taking = self { return true }
        return false
    }
}
