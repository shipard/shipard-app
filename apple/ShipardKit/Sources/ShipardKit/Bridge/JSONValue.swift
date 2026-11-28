import Foundation

/// Hodnota JSON — tvar, ve kterém mostem procházejí parametry a výsledky
/// a ve kterém přicházejí odpovědi serveru. Díky ní dispečer mostu nezávisí
/// na WebKitu ani na typech Foundation.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    // MARK: - Čtení

    public subscript(key: String) -> JSONValue? {
        if case .object(let object) = self {
            return object[key]
        }
        return nil
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var isNull: Bool { self == .null }

    // MARK: - Foundation (zprávy WebKitu, JSONSerialization)

    /// Hodnota, jak ji předává `WKScriptMessage.body` nebo `JSONSerialization`.
    /// Co do JSON nepatří (datum, binární data), vrací `nil`.
    public init?(foundation value: Any) {
        switch value {
        case is NSNull:
            self = .null
        case let number as NSNumber:
            // `NSNumber` nese i logickou hodnotu; rozliší ji jen typ CoreFoundation.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        case let string as String:
            self = .string(string)
        case let array as [Any]:
            var items: [JSONValue] = []
            items.reserveCapacity(array.count)
            for item in array {
                guard let converted = JSONValue(foundation: item) else { return nil }
                items.append(converted)
            }
            self = .array(items)
        case let dictionary as [String: Any]:
            var object: [String: JSONValue] = [:]
            for (key, item) in dictionary {
                guard let converted = JSONValue(foundation: item) else { return nil }
                object[key] = converted
            }
            self = .object(object)
        default:
            return nil
        }
    }

    /// Hodnota pro `replyHandler` WebKitu a pro `JSONSerialization`.
    public var foundation: Any {
        switch self {
        case .null:
            return NSNull()
        case .bool(let value):
            return NSNumber(value: value)
        case .number(let value):
            // Celé číslo zůstane celým číslem (`apiVersion: 1`, ne `1.0`).
            if value.rounded() == value, abs(value) <= 9_007_199_254_740_992 {
                return NSNumber(value: Int64(value))
            }
            return NSNumber(value: value)
        case .string(let value):
            return value
        case .array(let items):
            return items.map(\.foundation)
        case .object(let object):
            return object.mapValues(\.foundation)
        }
    }

    // MARK: - JSON text

    public static func parse(_ data: Data) -> JSONValue? {
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return JSONValue(foundation: value)
    }

    public func serialized() throws -> Data {
        try JSONSerialization.data(withJSONObject: foundation, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
    }
}

extension JSONValue: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
    public init(nilLiteral: ()) {
        self = .null
    }

    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    public init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    public init(floatLiteral value: Double) {
        self = .number(value)
    }

    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public init(arrayLiteral elements: JSONValue...) {
        self = .array(elements)
    }

    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}
