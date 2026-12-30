//
//  APOutboundURLGuard.swift
//  ActivityPub
//
//  Decides whether a URL that came from another server (or from a visitor) may be requested, so
//  a remote document cannot make this server call itself or its private network.
//  Created 30/12/26.
//

import Foundation

/// The check every outbound ActivityPub request goes through before it is sent.
///
/// It looks at the URL only: the scheme, the host's name, and the host's address when the host is
/// written as one. It does **not** resolve names, so a public hostname whose DNS record points at a
/// private address passes. Keep the server's network closed to that at the firewall.
///
/// Redirects have to be checked too: either turn them off in the HTTP client, or pass every
/// location through ``validate(_:allowInsecure:)-(URL,_)`` before following it.
public enum APOutboundURLGuard {
  // MARK: - Checking

  /// Returns `url` if it may be requested, and throws an ``APAbortError`` (400) if it may not.
  /// - Parameters:
  ///   - url: the URL about to be requested.
  ///   - allowInsecure: whether `http` is accepted as well as `https`. Leave it `false` outside
  ///     local development. Every other rule applies either way.
  /// - Returns: the same URL, so a call can wrap the value it checks.
  @discardableResult
  public static func validate(_ url: URL, allowInsecure: Bool = false) throws -> URL {
    if let reason = reasonToRefuse(url, allowInsecure: allowInsecure) {
      throw APAbortError(.badRequest, reason: "Refused outbound request: \(reason)")
    }

    return url
  }

  /// Parses `string` and returns the URL if it may be requested.
  /// - Parameters:
  ///   - string: the URL about to be requested, as it was received.
  ///   - allowInsecure: whether `http` is accepted as well as `https`.
  /// - Returns: the parsed URL.
  public static func validate(_ string: String, allowInsecure: Bool = false) throws -> URL {
    guard let url = URL(string: string) else {
      throw APAbortError(.badRequest, reason: "Refused outbound request: not a valid URL")
    }

    return try validate(url, allowInsecure: allowInsecure)
  }

  /// Whether `url` may be requested. See ``validate(_:allowInsecure:)-(URL,_)``.
  public static func allows(_ url: URL, allowInsecure: Bool = false) -> Bool {
    reasonToRefuse(url, allowInsecure: allowInsecure) == nil
  }

  // MARK: - Rules

  private static func reasonToRefuse(_ url: URL, allowInsecure: Bool) -> String? {
    guard let scheme = url.scheme?.lowercased(),
          scheme == "https" || (allowInsecure && scheme == "http") else {
      return "the scheme is not allowed"
    }

    guard url.user == nil, url.password == nil else {
      return "the URL carries user information"
    }

    guard let host = url.host, !host.isEmpty else {
      return "the URL has no host"
    }

    return isPublicHost(host) ? nil : "the host is not a public one"
  }

  /// Whether `host` is written as a public name or a public address.
  static func isPublicHost(_ host: String) -> Bool {
    // An IPv6 literal, with or without the brackets a URL puts round it.
    if host.contains(":") {
      var literal = Substring(host)

      if literal.hasPrefix("["), literal.hasSuffix("]") {
        literal = literal.dropFirst().dropLast()
      }

      guard let groups = parseIPv6(literal) else {
        return false
      }

      return isPublicIPv6(groups)
    }

    var name = host.lowercased()

    // One trailing dot marks a fully qualified name: `localhost.` is still `localhost`.
    if name.hasSuffix(".") {
      name.removeLast()
    }

    let labels = name.split(separator: ".", omittingEmptySubsequences: false)

    guard labels.allSatisfy(isPlainLabel), let last = labels.last else {
      return false
    }

    // A name whose last label is a number is an IPv4 address to every resolver, whatever its form
    // (`2130706433`, `0x7f.1`, `0177.0.0.1`). Only the plain dotted quad is accepted.
    if isNumeric(last) {
      guard let address = parseIPv4(name) else {
        return false
      }

      return isPublicIPv4(address)
    }

    guard labels.count > 1 else {
      return false
    }

    return !privateSuffixes.contains { name == $0 || name.hasSuffix(".\($0)") }
  }

  /// Names that never leave the machine or the local network.
  private static let privateSuffixes = ["localhost", "local", "internal", "home.arpa"]

  /// Letters, digits, hyphens and underscores: anything else (percent-encoding, Unicode digits)
  /// could be read as another host by the resolver than by this check.
  private static func isPlainLabel(_ label: Substring) -> Bool {
    !label.isEmpty && label.utf8.count <= 63 && label.utf8.allSatisfy { byte in
      switch byte {
      case UInt8(ascii: "a")...UInt8(ascii: "z"),
           UInt8(ascii: "0")...UInt8(ascii: "9"),
           UInt8(ascii: "-"),
           UInt8(ascii: "_"):
        return true
      default:
        return false
      }
    }
  }

  private static func isNumeric(_ label: Substring) -> Bool {
    if label.hasPrefix("0x") {
      return label.dropFirst(2).utf8.allSatisfy(isHexDigit)
    }

    return label.utf8.allSatisfy(isDigit)
  }

  private static func isDigit(_ byte: UInt8) -> Bool {
    byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
  }

  private static func isHexDigit(_ byte: UInt8) -> Bool {
    isDigit(byte) || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f"))
  }

  // MARK: - IPv4

  /// Parses a strict dotted quad: four decimal numbers from 0 to 255, without leading zeros.
  static func parseIPv4(_ string: some StringProtocol) -> UInt32? {
    let parts = string.split(separator: ".", omittingEmptySubsequences: false)

    guard parts.count == 4 else {
      return nil
    }

    var address: UInt32 = 0

    for part in parts {
      guard !part.isEmpty,
            part.utf8.count <= 3,
            part.utf8.allSatisfy(isDigit),
            part == "0" || !part.hasPrefix("0"),
            let octet = UInt8(part) else {
        return nil
      }

      address = address << 8 | UInt32(octet)
    }

    return address
  }

  /// Blocks that are not on the public internet, as an address and a prefix length.
  private static let privateIPv4Blocks: [(address: UInt32, prefix: UInt32)] = [
    (0x0000_0000, 8),  // 0.0.0.0/8, "this network"
    (0x0A00_0000, 8),  // 10.0.0.0/8, private
    (0x6440_0000, 10), // 100.64.0.0/10, carrier-grade NAT
    (0x7F00_0000, 8),  // 127.0.0.0/8, loopback
    (0xA9FE_0000, 16), // 169.254.0.0/16, link-local (cloud metadata)
    (0xAC10_0000, 12), // 172.16.0.0/12, private
    (0xC000_0000, 24), // 192.0.0.0/24, protocol assignments
    (0xC0A8_0000, 16), // 192.168.0.0/16, private
    (0xC612_0000, 15), // 198.18.0.0/15, benchmarking
    (0xE000_0000, 3)   // 224.0.0.0 and above, multicast, reserved and broadcast
  ]

  private static func isPublicIPv4(_ address: UInt32) -> Bool {
    !privateIPv4Blocks.contains { block in
      address >> (32 - block.prefix) == block.address >> (32 - block.prefix)
    }
  }

  // MARK: - IPv6

  /// Parses an IPv6 literal (without brackets) into its eight groups. A zone identifier
  /// (`fe80::1%en0`) is not accepted.
  static func parseIPv6(_ string: some StringProtocol) -> [UInt16]? {
    let text = String(string).lowercased()
    let halves = text.components(separatedBy: "::")

    guard halves.count <= 2 else {
      return nil
    }

    // Only the end of the whole address may be written as a dotted quad.
    guard let tail = parseGroups(halves[halves.count - 1], allowsIPv4: true) else {
      return nil
    }

    guard halves.count == 2 else {
      return tail.count == 8 ? tail : nil
    }

    guard let head = parseGroups(halves[0], allowsIPv4: false),
          head.count + tail.count < 8 else {
      return nil
    }

    return head + Array(repeating: 0, count: 8 - head.count - tail.count) + tail
  }

  private static func parseGroups(_ string: String, allowsIPv4: Bool) -> [UInt16]? {
    guard !string.isEmpty else {
      return []
    }

    let parts = string.split(separator: ":", omittingEmptySubsequences: false)
    var groups: [UInt16] = []

    for (index, part) in parts.enumerated() {
      if part.contains(".") {
        guard allowsIPv4, index == parts.count - 1, let address = parseIPv4(part) else {
          return nil
        }

        groups.append(UInt16(address >> 16))
        groups.append(UInt16(address & 0xFFFF))
        continue
      }

      guard !part.isEmpty,
            part.utf8.count <= 4,
            part.utf8.allSatisfy(isHexDigit),
            let group = UInt16(part, radix: 16) else {
        return nil
      }

      groups.append(group)
    }

    return groups.count <= 8 ? groups : nil
  }

  private static func isPublicIPv6(_ groups: [UInt16]) -> Bool {
    guard groups.count == 8 else {
      return false
    }

    let first = groups[0]

    if first & 0xFE00 == 0xFC00    // fc00::/7, unique local
        || first & 0xFFC0 == 0xFE80 // fe80::/10, link-local
        || first & 0xFFC0 == 0xFEC0 // fec0::/10, site-local (deprecated)
        || first & 0xFF00 == 0xFF00 { // ff00::/8, multicast
      return false
    }

    // Addresses that carry an IPv4 one are as public as the address they carry.
    let trailing = UInt32(groups[6]) << 16 | UInt32(groups[7])
    let leadingZeros = groups.prefix { $0 == 0 }.count

    // `::`, `::1` and the IPv4-compatible `::a.b.c.d`.
    if leadingZeros >= 6 {
      return trailing > 1 && isPublicIPv4(trailing)
    }

    // `::ffff:a.b.c.d` (mapped) and `::ffff:0:a.b.c.d` (translated).
    if leadingZeros == 5, groups[5] == 0xFFFF {
      return isPublicIPv4(trailing)
    }

    if leadingZeros == 4, groups[4] == 0xFFFF, groups[5] == 0 {
      return isPublicIPv4(trailing)
    }

    // 64:ff9b::/96 (NAT64); 64:ff9b:1::/48 is its local-use sibling.
    if groups[0] == 0x64, groups[1] == 0xFF9B {
      return groups[2...5].allSatisfy { $0 == 0 } && isPublicIPv4(trailing)
    }

    // 2002::/16 (6to4) carries the address right after the prefix.
    if groups[0] == 0x2002 {
      return isPublicIPv4(UInt32(groups[1]) << 16 | UInt32(groups[2]))
    }

    return true
  }
}
