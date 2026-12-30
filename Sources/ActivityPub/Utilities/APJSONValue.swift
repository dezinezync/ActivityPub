//
//  APJSONValue.swift
//  ActivityPub
//
//  Reads JSON-LD properties that servers write in more than one shape.
//  Created 30/12/26.
//

import Foundation

/// Any JSON value.
///
/// ActivityStreams lets a property hold a value, an object that describes it, or a list of either,
/// and servers use all three. This reads whatever is there and finds the part that is of use.
enum APJSONValue: Decodable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([APJSONValue])
  case object([String: APJSONValue])

  /// How deeply a document may be nested. Real activities and actors stay well below ten.
  static let maximumDepth = 32

  private struct Key: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) {
      self.stringValue = stringValue
    }

    init?(intValue: Int) {
      nil
    }
  }

  /// Reads any value. A number that cannot be represented reads as `null`.
  ///
  /// This calls itself once for every level of nesting, and the document comes from a stranger, so
  /// there is a limit: without one, a kilobyte of brackets overflows the stack.
  /// - Throws: when the value is more than ``maximumDepth`` levels deep.
  init(from decoder: Decoder) throws {
    guard decoder.codingPath.count < Self.maximumDepth else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "The document is nested too deeply"))
    }

    // The containers are read by hand so that this error leaves them. `try?` on a whole array or
    // dictionary would turn it into `null`.
    if var list = try? decoder.unkeyedContainer() {
      var values: [APJSONValue] = []

      while !list.isAtEnd {
        values.append(try list.decode(APJSONValue.self))
      }

      self = .array(values)
      return
    }

    if let object = try? decoder.container(keyedBy: Key.self) {
      var values: [String: APJSONValue] = [:]

      for key in object.allKeys {
        values[key.stringValue] = try object.decode(APJSONValue.self, forKey: key)
      }

      self = .object(values)
      return
    }

    let container = try decoder.singleValueContainer()

    if let value = try? container.decode(String.self) {
      self = .string(value)
    }
    else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    }
    else if let value = try? container.decode(Double.self) {
      self = .number(value)
    }
    else {
      self = .null
    }
  }

  /// Checks how deeply a document is nested, before anything parses it.
  ///
  /// The JSON parser calls itself for every level too, and allows 512 of them, which is more than a
  /// small stack may have room for. This only counts brackets, so it needs no stack.
  /// - Throws: when `document` is more than ``maximumDepth`` levels deep, or is not UTF-8. In any
  ///   other encoding the brackets could not be told from the bytes of other characters.
  static func checkDepth(of document: some Sequence<UInt8>) throws {
    var depth = 0
    var isString = false
    var isEscaped = false

    for byte in document {
      guard byte != 0 else {
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The document is not UTF-8"))
      }

      if isEscaped {
        isEscaped = false
      }
      else if isString {
        isEscaped = byte == UInt8(ascii: "\\")
        isString = byte != UInt8(ascii: "\"")
      }
      else if byte == UInt8(ascii: "\"") {
        isString = true
      }
      else if byte == UInt8(ascii: "[") || byte == UInt8(ascii: "{") {
        depth += 1

        guard depth <= maximumDepth else {
          throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The document is nested too deeply"))
        }
      }
      else if byte == UInt8(ascii: "]") || byte == UInt8(ascii: "}") {
        depth -= 1
      }
    }
  }

  /// The value as text: the string itself, or the first one in a list.
  var text: String? {
    switch self {
    case .string(let value):
      return value
    case .array(let values):
      return values.lazy.compactMap(\.text).first
    case .null, .bool, .number, .object:
      return nil
    }
  }

  /// The URL the value stands for: the string itself, the `url`, `href` or `id` of an object, or the
  /// first of these in a list.
  var link: String? {
    switch self {
    case .string(let value):
      return value.isEmpty ? nil : value
    case .array(let values):
      return values.lazy.compactMap(\.link).first
    case .object(let object):
      return ["url", "href", "id"].lazy.compactMap { object[$0]?.link }.first
    case .null, .bool, .number:
      return nil
    }
  }

  /// The value as a flag.
  var flag: Bool? {
    guard case .bool(let value) = self else {
      return nil
    }

    return value
  }
}

// MARK: - Containers
/// A value that reads as `nil`, instead of failing its whole list, when it is not a `Value`.
private struct Lossy<Value: Decodable>: Decodable {
  let value: Value?

  init(from decoder: Decoder) throws {
    value = try? Value(from: decoder)
  }
}

extension KeyedDecodingContainer {
  /// Whatever is under `key`, or `nil` when there is nothing.
  /// - Throws: when it is nested too deeply.
  func json(_ key: Key) throws -> APJSONValue? {
    try decodeIfPresent(APJSONValue.self, forKey: key)
  }

  /// Every usable `Value` under `key`, which may hold one or a list. The rest are left out.
  func all<Value: Decodable>(_ type: Value.Type, _ key: Key) -> [Value] {
    if let values = try? decode([Lossy<Value>].self, forKey: key) {
      return values.compactMap(\.value)
    }

    return (try? decode(Value.self, forKey: key)).map { [$0] } ?? []
  }

  /// The first usable `Value` under `key`, which may hold one or a list.
  func first<Value: Decodable>(_ type: Value.Type, _ key: Key) -> Value? {
    all(type, key).first
  }

  /// The error for a `key` that has to be there and is not, or is of no use.
  func unusable(_ key: Key) -> DecodingError {
    .dataCorruptedError(forKey: key, in: self, debugDescription: "\(key.stringValue) is missing or not usable")
  }
}
