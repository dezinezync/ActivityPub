//
//  APAcceptHeader.swift
//  ActivityPub
//
//  Tells from an Accept header whether a client wants an ActivityPub document or a page.
//  Created 30/12/26.
//

import Foundation

/// What a client says it can read, in its `Accept` header.
public struct APAcceptHeader: Sendable {
  /// One type of the list, with its parameters by their lower-case names.
  private struct Range {
    let type: String
    let parameters: [String: String]
    
    /// How much the client wants it, from 0 to 1. One that is written wrong counts as 1.
    var quality: Double {
      guard let text = parameters["q"], let value = Double(text), value.isFinite else {
        return 1
      }
      
      return min(max(value, 0), 1)
    }
    
    /// Whether this is one of ActivityPub's two media types. JSON-LD with a profile that is not
    /// ActivityStreams is something else, and JSON-LD without one is taken for it, because servers
    /// leave the profile out.
    var isActivityPub: Bool {
      switch type {
      case "application/activity+json":
        return true
      case "application/ld+json":
        guard let profile = parameters["profile"] else {
          return true
        }
        
        return profile.split(whereSeparator: \.isWhitespace).contains { uri in
          let uri = uri.lowercased()
          return uri == "https://www.w3.org/ns/activitystreams" || uri == "http://www.w3.org/ns/activitystreams"
        }
      default:
        return false
      }
    }
    
    var isHTML: Bool {
      type == "text/html" || type == "application/xhtml+xml"
    }
  }
  
  /// How much the client wants an ActivityPub document: 0 when it does not name one.
  public let activityPubQuality: Double
  
  /// How much the client wants a page: 0 when it does not name one.
  public let htmlQuality: Double
  
  /// - Parameter value: the header. Join several with a comma. Wildcards are not counted: every
  ///   client sends them, so they say nothing.
  public init(_ value: String) {
    let ranges = Self.split(value, at: ",").compactMap(Self.range(_:))
    activityPubQuality = ranges.filter(\.isActivityPub).map(\.quality).max() ?? 0
    htmlQuality = ranges.filter(\.isHTML).map(\.quality).max() ?? 0
  }
  
  /// Whether to answer with an ActivityPub document at a URL that has a page too. The client has to
  /// name one, and want it at least as much as a page.
  public var prefersActivityPub: Bool {
    activityPubQuality > 0 && activityPubQuality >= htmlQuality
  }
  
  /// Whether to answer with a page at the URL of an ActivityPub document: a browser does, and
  /// a client that names neither does not.
  public var prefersHTML: Bool {
    htmlQuality > activityPubQuality
  }
  
  private static func range(_ text: String) -> Range? {
    let parts = split(text, at: ";").map { $0.trimmingCharacters(in: .whitespaces) }
    
    guard let type = parts.first?.lowercased(), !type.isEmpty else {
      return nil
    }
    
    var parameters: [String: String] = [:]
    
    for part in parts.dropFirst() {
      let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      
      guard pair.count == 2 else {
        continue
      }
      
      let name = pair[0].trimmingCharacters(in: .whitespaces).lowercased()
      parameters[name] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t"))
    }
    
    return Range(type: type, parameters: parameters)
  }
  
  /// Splits `text` at `separator`, except between double quotes.
  private static func split(_ text: String, at separator: Character) -> [String] {
    var parts = [""]
    var isQuoted = false
    
    for character in text {
      if character == separator && !isQuoted {
        parts.append("")
        continue
      }
      
      if character == "\"" {
        isQuoted.toggle()
      }
      
      parts[parts.count - 1].append(character)
    }
    
    return parts
  }
}

#if canImport(Vapor)
import Vapor

public extension HTTPHeaders {
  /// What the client can read, from all of its `Accept` headers.
  var activityPubAccept: APAcceptHeader {
    APAcceptHeader(self[.accept].joined(separator: ","))
  }
  
  /// Says that the answer depends on a header of the request, unless it says so already.
  mutating func addVary(_ header: String) {
    let names = self[canonicalForm: "vary"].map { $0.lowercased() }
    
    guard !names.contains("*"), !names.contains(header.lowercased()) else {
      return
    }
    
    add(name: .vary, value: header)
  }
}
#endif
