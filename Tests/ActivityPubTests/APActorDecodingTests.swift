//
//  APActorDecodingTests.swift
//  ActivityPub
//
//  Reading the actor documents of other server software.
//  Created 30/12/26.
//
//  Those documents are in Fixtures. They are hand-written approximations, not captured payloads.
//

import NIOCore
import XCTest
@testable import ActivityPub

final class APActorDecodingTests: XCTestCase {
  private func decode(_ document: String) throws -> APMastodonProfile {
    try JSONDecoder().decode(APMastodonProfile.self, from: Data(document.utf8))
  }

  // MARK: Tests
  /// What only some servers' actors have. ``FixtureTests`` reads the rest.
  func testWhatServersLeaveOut() throws {
    XCTAssertEqual(try Fixture.decode(APMastodonProfile.self, "lemmy", "actor").url, "https://lemmy.example/u/maya")
    XCTAssertEqual(try Fixture.decode(APMastodonProfile.self, "gotosocial", "actor").attachment.map(\.value), ["she/her"])
  }

  func testTags() throws {
    let tags = try XCTUnwrap(try Fixture.decode(APMastodonProfile.self, "mastodon", "actor").tag)
    XCTAssertEqual(tags.map(\.type), ["Hashtag", "Emoji"])
    XCTAssertEqual(tags.map(\.id), ["https://mastodon.example/tags/ceramics", "https://mastodon.example/emojis/1"])
    XCTAssertEqual(tags.map(\.updated), [nil, Date(timeIntervalSince1970: 1_675_397_106)])
    XCTAssertEqual(tags.last?.icon?.url, "https://files.example/blob.png")
    XCTAssertNil(try Fixture.decode(APMastodonProfile.self, "lemmy", "actor").tag)
  }

  func testAProfileSurvivesTheCache() throws {
    for server in Fixture.servers {
      let profile = try Fixture.decode(APMastodonProfile.self, server, "actor")
      let copy = try JSONDecoder().decode(APMastodonProfile.self, from: JSONEncoder().encode(profile))
      XCTAssertEqual(copy.id, profile.id)
      XCTAssertEqual(copy.publicKey.publicKeyPem, profile.publicKey.publicKeyPem)
      XCTAssertEqual(copy.endpoints.sharedInbox, profile.endpoints.sharedInbox)
      XCTAssertEqual(copy.icon?.url, profile.icon?.url)
      XCTAssertEqual(copy.tag?.map(\.updated), profile.tag?.map(\.updated))
    }
  }

  func testOneValueInAnyShape() throws {
    func profile(_ properties: String) throws -> APMastodonProfile {
      try decode(#"""
      {"id": "https://a.example/u", "inbox": "https://a.example/u/inbox",
       "publicKey": {"id": "https://a.example/u#k", "controller": "https://a.example/u", "publicKeyPem": "PEM"}, \#(properties)}
      """#)
    }

    let link = "https://a.example/x"

    for value in [
      #""\#(link)""#, #"{"type": "Link", "href": "\#(link)"}"#, #"{"type": "Image", "url": "\#(link)"}"#,
      #"[null, {"type": "Link", "mediaType": "text/html", "href": "\#(link)"}, "https://a.example/y"]"#,
      #"{"type": "Image", "url": [{"type": "Link", "href": "\#(link)"}]}"#
    ] {
      XCTAssertEqual(try profile(#""url": \#(value)"#).url, link, value)
      XCTAssertEqual(try profile(#""icon": \#(value)"#).icon?.url, link, value)
    }

    let odd = try profile(#""type": ["Person", "x:Artist"], "url": 7, "icon": [], "endpoints": null, "tag": {"type": "Hashtag"}, "attachment": ["x", {"type": "Link", "name": "Shop", "href": "\#(link)"}], "discoverable": "yes", "published": 12"#)
    XCTAssertEqual(odd.type, "Person")
    XCTAssertEqual(odd.url, "https://a.example/u")
    XCTAssertNil(odd.icon)
    XCTAssertNil(odd.endpoints.sharedInbox)
    XCTAssertEqual(odd.tag?.count, 1)
    XCTAssertEqual(odd.attachment.map(\.value), [link])
    XCTAssertNil(odd.discoverable)
    XCTAssertEqual(odd.publicKey.owner, "https://a.example/u")
  }

  /// Runs `body` on a thread with the stack that musl gives one by default.
  private func onSmallStack(_ body: @escaping @Sendable () -> Void) {
    let done = expectation(description: "The thread finished")
    let thread = Thread {
      body()
      done.fulfill()
    }

    thread.stackSize = 128 * 1024
    thread.start()
    wait(for: [done], timeout: 10)
  }

  private static func refuseNestedDocuments() {
    for (open, close) in [("[", "]"), (#"{"a":"#, "}")] {
      let nested = String(repeating: open, count: 500) + (open == "[" ? "" : "1") + String(repeating: close, count: 500)

      for property in ["type", "actor", "object"] {
        XCTAssertThrowsError(try APActivityEnvelope(body: Data("{\"\(property)\":\(nested)}".utf8))) { error in
          XCTAssertEqual((error as? APAbortError)?.status, .badRequest)
        }
      }

      XCTAssertThrowsError(try decodeActorProfile(from: ByteBuffer(string: "{\"id\":\(nested)}"), using: JSONDecoder()))
    }
  }

  func testADeeplyNestedDocumentIsRefused() {
    onSmallStack {
      Self.refuseNestedDocuments()
    }

    // The decoder has the same limit when nothing checked the document first.
    func value(depth: Int) throws -> APJSONValue {
      try JSONDecoder().decode(APJSONValue.self, from: Data((String(repeating: "[", count: depth) + String(repeating: "]", count: depth)).utf8))
    }

    XCTAssertNoThrow(try value(depth: APJSONValue.maximumDepth))
    XCTAssertThrowsError(try value(depth: APJSONValue.maximumDepth + 1))
    XCTAssertThrowsError(try value(depth: 100))
  }

  func testCountingDepth() {
    let limit = APJSONValue.maximumDepth
    let deep = String(repeating: "[", count: limit + 1)

    for fine in [
      String(repeating: "[", count: limit) + String(repeating: "]", count: limit), "[\"\(deep)\"]", #"["\"\#(deep)\\"]"#,
      String(repeating: "[]", count: 1000), ""
    ] {
      XCTAssertNoThrow(try APJSONValue.checkDepth(of: fine.utf8), fine)
    }

    // The last string ends at its second quote, so the brackets after it are real.
    for bad in [deep, #"["\\", \#(deep)"#] {
      XCTAssertThrowsError(try APJSONValue.checkDepth(of: bad.utf8), bad)
    }

    XCTAssertThrowsError(try APJSONValue.checkDepth(of: Data("[]".data(using: .utf16LittleEndian) ?? Data())))
  }

  func testNullsAreKeptInTheirPlace() throws {
    let value = try JSONDecoder().decode(APJSONValue.self, from: Data(#"{"a":null,"b":[null,true,1.5,"x"]}"#.utf8))

    guard case .object(let object) = value, case .null = object["a"], case .array(let list) = object["b"] else {
      return XCTFail("\(value)")
    }

    XCTAssertEqual(list.count, 4)
    XCTAssertEqual(object["b"]?.text, "x")
  }

  func testWhatAnActorCannotDoWithout() {
    let key = #""publicKey": {"id": "https://a.example/u#k", "owner": "https://a.example/u", "publicKeyPem": "PEM"}"#

    for document in [
      #"{"inbox": "https://a.example/u/inbox", \#(key)}"#,
      #"{"id": "https://a.example/u", \#(key)}"#,
      #"{"id": "https://a.example/u", "inbox": "https://a.example/u/inbox"}"#,
      #"{"id": "https://a.example/u", "inbox": "https://a.example/u/inbox", "publicKey": {"id": "https://a.example/u#k"}}"#
    ] {
      XCTAssertThrowsError(try decode(document), document)
    }
  }
}
