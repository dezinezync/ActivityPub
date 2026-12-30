//
//  APIdentifier.swift
//  ActivityPub
//
//  Compares the URLs that ActivityPub uses as identifiers (actors, objects, keys).
//  Created 30/12/26.
//

import Foundation

/// Compares ActivityPub identifiers, which are URLs, without being caught out by spelling.
public enum APIdentifier {
  /// The canonical spelling of an identifier: the scheme and host in lower case, no default port,
  /// no fragment and no trailing slash.
  /// - Parameter identifier: an absolute `http` or `https` URL.
  /// - Returns: the canonical form, or `nil` when `identifier` is not such a URL or carries user
  ///   information, in which case it equals nothing.
  public static func normalized(_ identifier: String) -> String? {
    guard let (components, scheme, authority) = parse(identifier) else {
      return nil
    }

    var path = Substring(components.percentEncodedPath)

    while path.hasSuffix("/") {
      path.removeLast()
    }

    let query = components.percentEncodedQuery.map { "?\($0)" } ?? ""

    return "\(scheme)://\(authority)\(path)\(query)"
  }

  /// Whether two identifiers name the same thing. An invalid identifier equals nothing.
  public static func areEqual(_ lhs: String, _ rhs: String) -> Bool {
    guard let lhs = normalized(lhs),
          let rhs = normalized(rhs) else {
      return false
    }

    return lhs == rhs
  }

  /// Whether two key ids are the same. Unlike ``areEqual(_:_:)`` this compares the fragment, which
  /// is what tells one key of an actor from another.
  static func areSameKey(_ lhs: String, _ rhs: String) -> Bool {
    areEqual(lhs, rhs) && URLComponents(string: lhs)?.fragment == URLComponents(string: rhs)?.fragment
  }

  /// Whether two identifiers are on the same host and port.
  public static func haveSameHost(_ lhs: String, _ rhs: String) -> Bool {
    guard let lhs = parse(lhs),
          let rhs = parse(rhs) else {
      return false
    }

    return lhs.authority == rhs.authority
  }

  /// Splits an identifier into what the comparisons need. `authority` is the host in lower case,
  /// followed by the port when it is not the scheme's own.
  private static func parse(_ identifier: String) -> (components: URLComponents, scheme: String, authority: String)? {
    guard let components = URLComponents(string: identifier),
          let scheme = components.scheme?.lowercased(),
          scheme == "https" || scheme == "http",
          components.user == nil,
          components.password == nil,
          let host = components.host?.lowercased(),
          !host.isEmpty else {
      return nil
    }

    guard let port = components.port, port != (scheme == "https" ? 443 : 80) else {
      return (components, scheme, host)
    }

    return (components, scheme, "\(host):\(port)")
  }
}
