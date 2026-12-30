//
//  APOutboundURLGuardTests.swift
//  ActivityPub
//
//  Which URLs may be requested, and how identifiers are compared.
//  Created 30/12/26.
//

import XCTest
@testable import ActivityPub

final class APOutboundURLGuardTests: XCTestCase {
  private func assertRefused(_ strings: [String], allowInsecure: Bool = false, line: UInt = #line) {
    for string in strings {
      XCTAssertThrowsError(try APOutboundURLGuard.validate(string, allowInsecure: allowInsecure), string, line: line) { error in
        XCTAssertEqual((error as? APAbortError)?.status, .badRequest, string, line: line)
      }
    }
  }

  private func assertAllowed(_ strings: [String], allowInsecure: Bool = false, line: UInt = #line) {
    for string in strings {
      XCTAssertNoThrow(try APOutboundURLGuard.validate(string, allowInsecure: allowInsecure), string, line: line)
    }
  }

  func testPublicURLsAreAllowed() {
    assertAllowed([
      "https://mastodon.social/users/Gargron",
      "https://MASTODON.social/inbox",
      "https://mastodon.social./inbox",
      "https://social.example.co.uk:8443/inbox?a=b",
      "https://xn--bcher-kva.example/",
      "https://8.8.8.8/",
      "https://100.63.255.255/",
      "https://100.128.0.1/",
      "https://172.15.0.1/",
      "https://172.32.0.1/",
      "https://192.0.1.1/",
      "https://198.17.0.1/",
      "https://198.20.0.1/",
      "https://223.255.255.255/",
      "https://[2606:4700:4700::1111]/",
      "https://[::ffff:8.8.8.8]/",
      "https://localhost.example.com/",
      "https://internal.example.com/",
      "https://10.example.com/"
    ])
  }

  func testOnlyHTTPSUnlessInsecureIsAllowed() {
    assertRefused(["http://example.com/"])
    assertAllowed(["http://example.com/", "HTTP://example.com/"], allowInsecure: true)
    assertRefused([
      "ftp://example.com/", "file:///etc/passwd", "gopher://example.com/", "javascript:alert(1)",
      "//example.com/", "example.com", "/etc/passwd", "", "https://", "https:///path"
    ], allowInsecure: true)
  }

  func testInsecureOnlyRelaxesTheScheme() {
    assertRefused(["http://localhost/", "http://127.0.0.1:6379/", "http://169.254.169.254/"], allowInsecure: true)
  }

  func testUserInformationIsRefused() {
    assertRefused(["https://user@example.com/", "https://user:pass@example.com/", "https://example.com@127.0.0.1/"])
  }

  func testLocalNamesAreRefused() {
    assertRefused([
      "https://localhost/", "https://LOCALHOST/", "https://localhost./", "https://app.localhost/",
      "https://printer.local/", "https://db.internal/", "https://metadata.google.internal/",
      "https://router.home.arpa/", "https://redis/", "https://intranet:8080/", "https://a..example.com/",
      "https://%6c%6f%63%61%6c%68%6f%73%74/"
    ])
  }

  func testPrivateIPv4AddressesAreRefused() {
    assertRefused([
      "https://0.0.0.0/", "https://0.1.2.3/", "https://10.0.0.1/", "https://10.255.255.255/",
      "https://100.64.0.1/", "https://100.127.255.255/", "https://127.0.0.1/", "https://127.255.255.254/",
      "https://127.0.0.1./", "https://169.254.169.254/latest/meta-data", "https://172.16.0.1/",
      "https://172.31.255.255/", "https://192.0.0.1/", "https://192.168.1.110/", "https://198.18.0.1/",
      "https://198.19.255.255/", "https://224.0.0.1/", "https://239.255.255.255/", "https://240.0.0.1/",
      "https://255.255.255.255/"
    ])
  }

  func testOddIPv4FormsAreRefused() {
    assertRefused([
      "https://2130706433/", "https://0x7f000001/", "https://0x7f.0.0.1/", "https://0x7f.1/",
      "https://127.1/", "https://127.0.1/", "https://0177.0.0.1/", "https://127.0.0.01/",
      "https://127.0.0.0x1/", "https://256.0.0.1/", "https://1.2.3.4.5/", "https://8.8.8.0x8/",
      "https://017700000001/", "https://8.8.2056/", "https://foo.1/"
    ])
  }

  func testPrivateIPv6AddressesAreRefused() {
    assertRefused([
      "https://[::1]/", "https://[::]/", "https://[0:0:0:0:0:0:0:1]/", "https://[fe80::1]/",
      "https://[febf::1]/", "https://[fc00::1]/", "https://[fd12:3456:789a::1]/", "https://[ff02::1]/",
      "https://[::ffff:127.0.0.1]/", "https://[::ffff:7f00:1]/", "https://[::ffff:10.0.0.1]/",
      "https://[::ffff:169.254.169.254]/", "https://[::127.0.0.1]/", "https://[64:ff9b::7f00:1]/",
      "https://[2002:7f00:1::]/"
    ])
  }

  func testIPv6Parsing() {
    XCTAssertEqual(APOutboundURLGuard.parseIPv6("::"), [0, 0, 0, 0, 0, 0, 0, 0])
    XCTAssertEqual(APOutboundURLGuard.parseIPv6("2001:db8::1"), [0x2001, 0xDB8, 0, 0, 0, 0, 0, 1])
    XCTAssertEqual(APOutboundURLGuard.parseIPv6("::ffff:1.2.3.4"), [0, 0, 0, 0, 0, 0xFFFF, 0x0102, 0x0304])

    for malformed in ["", ":", ":::", "1::2::3", "1:2:3", "12345::", "g::1", "fe80::1%en0", "1:2:3:4:5:6:7:8:9", "1.2.3.4::", "::1.2.3"] {
      XCTAssertNil(APOutboundURLGuard.parseIPv6(malformed), malformed)
    }
  }

  func testIdentifiersCompareByTheirCanonicalForm() {
    let id = "https://example.com/users/maya"

    for same in ["HTTPS://Example.COM/users/maya", "\(id)/", "\(id)#main-key", "https://example.com:443/users/maya"] {
      XCTAssertTrue(APIdentifier.areEqual(id, same), same)
    }

    for other in [
      "http://example.com/users/maya", "https://example.com/users/Maya", "https://example.com/users/maya2",
      "https://example.com:8443/users/maya", "https://example.com.evil.example/users/maya",
      "https://example.com@evil.example/users/maya", "\(id)?a=b", "", "maya"
    ] {
      XCTAssertFalse(APIdentifier.areEqual(id, other), other)
    }

    XCTAssertFalse(APIdentifier.areEqual("not a url", "not a url"))
  }
}
