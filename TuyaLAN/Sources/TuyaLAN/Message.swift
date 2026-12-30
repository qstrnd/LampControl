import Foundation

/// The value of one data point (DP).
public enum DPValue: Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case string(String)
}

extension DPValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

typealias DataPoints = [String: DPValue]

enum Message {
    /// "3.5" and 12 zero bytes, sent before the JSON of control and status push messages.
    static let versionHeader = Data("3.5".utf8) + Data(count: 12)

    static let query = Data("{}".utf8)

    /// The envelope is written by hand to keep the same key order as TinyTuya.
    static func control(_ points: DataPoints, timestamp: Int) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let dps = String(decoding: try encoder.encode(points), as: UTF8.self)
        return versionHeader + Data(#"{"protocol":5,"t":\#(timestamp),"data":{"dps":\#(dps)}}"#.utf8)
    }

    /// Messages from the lamp start with a 4-byte return code; 0 means success.
    static func splitReturnCode(_ payload: Data) throws -> (code: UInt32, body: Data) {
        guard payload.count >= 4 else { throw TuyaError.unexpectedPayload }
        return (payload.bigEndianUInt32(at: 0), Data(payload.dropFirst(4)))
    }

    /// Reads the data points from `{"dps":{}}` or `{"data":{"dps":{}}}`.
    /// Values of types this lamp doesn't use are skipped.
    static func dataPoints(from body: Data) throws -> DataPoints {
        struct Lossy: Decodable {
            let value: DPValue?
            init(from decoder: any Decoder) throws { value = try? DPValue(from: decoder) }
        }
        struct Report: Decodable {
            struct Nested: Decodable { let dps: [String: Lossy]? }
            let dps: [String: Lossy]?
            let data: Nested?
        }
        let json = body.starts(with: versionHeader.prefix(3)) ? body.dropFirst(versionHeader.count) : body
        guard let report = try? JSONDecoder().decode(Report.self, from: Data(json)),
              let dps = report.dps ?? report.data?.dps else {
            throw TuyaError.unexpectedPayload
        }
        return dps.compactMapValues(\.value)
    }
}
