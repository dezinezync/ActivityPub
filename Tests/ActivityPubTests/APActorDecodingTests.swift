//
//  APActorDecodingTests.swift
//  ActivityPub
//
//  Reading the actor documents of other server software.
//  Created 30/12/26.
//
//  The documents below are hand-written approximations of what each server sends, from knowledge of
//  its format. They are not captured payloads.
//

import NIOCore
import XCTest
@testable import ActivityPub

final class APActorDecodingTests: XCTestCase {
  private static let pem = #"-----BEGIN PUBLIC KEY-----\nMIIB\n-----END PUBLIC KEY-----\n"#

  // MARK: Documents
  private static let mastodon = #"""
  {
    "@context": ["https://www.w3.org/ns/activitystreams", "https://w3id.org/security/v1", {"toot": "http://joinmastodon.org/ns#", "Emoji": "toot:Emoji"}],
    "id": "https://mastodon.example/users/maya", "type": "Person",
    "following": "https://mastodon.example/users/maya/following", "followers": "https://mastodon.example/users/maya/followers",
    "inbox": "https://mastodon.example/users/maya/inbox", "outbox": "https://mastodon.example/users/maya/outbox",
    "featured": "https://mastodon.example/users/maya/collections/featured", "featuredTags": "https://mastodon.example/users/maya/collections/tags",
    "preferredUsername": "maya", "name": "Maya :blob:", "summary": "<p>Ceramics</p>", "url": "https://mastodon.example/@maya",
    "manuallyApprovesFollowers": false, "discoverable": true, "indexable": false, "published": "2022-11-01T00:00:00Z", "memorial": false,
    "publicKey": {"id": "https://mastodon.example/users/maya#main-key", "owner": "https://mastodon.example/users/maya", "publicKeyPem": "\#(pem)"},
    "tag": [
      {"type": "Hashtag", "href": "https://mastodon.example/tags/ceramics", "name": "#ceramics"},
      {"id": "https://mastodon.example/emojis/1", "type": "Emoji", "name": ":blob:", "updated": "2023-02-03T04:05:06Z",
       "icon": {"type": "Image", "mediaType": "image/png", "url": "https://files.example/blob.png"}}
    ],
    "attachment": [{"type": "PropertyValue", "name": "Site", "value": "<a href=\"https://maya.example\">maya.example</a>"}],
    "endpoints": {"sharedInbox": "https://mastodon.example/inbox"},
    "icon": {"type": "Image", "mediaType": "image/jpeg", "url": "https://files.example/maya.jpg"}
  }
  """#

  private static let misskey = #"""
  {
    "@context": ["https://www.w3.org/ns/activitystreams", {"misskey": "https://misskey-hub.net/ns#", "isCat": "misskey:isCat"}],
    "type": "Person", "id": "https://misskey.example/users/9abc", "inbox": "https://misskey.example/users/9abc/inbox",
    "outbox": "https://misskey.example/users/9abc/outbox", "followers": "https://misskey.example/users/9abc/followers",
    "following": "https://misskey.example/users/9abc/following", "featured": "https://misskey.example/users/9abc/collections/featured",
    "sharedInbox": "https://misskey.example/inbox", "endpoints": {"sharedInbox": "https://misskey.example/inbox"},
    "url": "https://misskey.example/@maya", "preferredUsername": "maya", "name": null, "summary": null, "_misskey_summary": null,
    "icon": {"type": "Image", "url": "https://misskey.example/avatar.webp", "sensitive": false, "name": null}, "image": null, "tag": [],
    "manuallyApprovesFollowers": false, "discoverable": true,
    "publicKey": {"id": "https://misskey.example/users/9abc#main-key", "type": "Key", "owner": "https://misskey.example/users/9abc", "publicKeyPem": "\#(pem)"},
    "isCat": true, "vcard:bday": "2000-01-01"
  }
  """#

  private static let akkoma = #"""
  {
    "@context": ["https://www.w3.org/ns/activitystreams", "https://akkoma.example/schemas/litepub-0.1.jsonld", {"@language": "und"}],
    "alsoKnownAs": [], "attachment": [{"type": "PropertyValue", "name": "Kiln", "value": "gas"}], "capabilities": {"acceptsChatMessages": true},
    "discoverable": false, "endpoints": {"oauthAuthorizationEndpoint": "https://akkoma.example/oauth/authorize", "sharedInbox": "https://akkoma.example/inbox"},
    "featured": "https://akkoma.example/users/maya/collections/featured", "followers": "https://akkoma.example/users/maya/followers",
    "following": "https://akkoma.example/users/maya/following", "id": "https://akkoma.example/users/maya",
    "icon": {"type": "Image", "url": "https://akkoma.example/media/maya.png"}, "inbox": "https://akkoma.example/users/maya/inbox",
    "manuallyApprovesFollowers": false, "name": "Maya", "outbox": "https://akkoma.example/users/maya/outbox", "preferredUsername": "maya",
    "publicKey": {"id": "https://akkoma.example/users/maya#main-key", "owner": "https://akkoma.example/users/maya", "publicKeyPem": "\#(pem)"},
    "summary": "", "tag": [{"icon": {"type": "Image", "url": "https://akkoma.example/e.png"}, "id": "https://akkoma.example/e.png", "name": ":e:", "type": "Emoji", "updated": "1970-01-01T00:00:00Z"}],
    "type": "Person", "url": "https://akkoma.example/users/maya"
  }
  """#

  private static let goToSocial = #"""
  {
    "@context": ["https://w3id.org/security/v1", "https://www.w3.org/ns/activitystreams", {"schema": "http://schema.org#"}],
    "discoverable": true, "endpoints": {"sharedInbox": "https://gts.example/users/maya/inbox"},
    "featured": "https://gts.example/users/maya/collections/featured", "followers": "https://gts.example/users/maya/followers",
    "following": "https://gts.example/users/maya/following", "id": "https://gts.example/users/maya", "inbox": "https://gts.example/users/maya/inbox",
    "manuallyApprovesFollowers": true, "name": "Maya", "outbox": "https://gts.example/users/maya/outbox", "preferredUsername": "maya",
    "publicKey": {"id": "https://gts.example/users/maya/main-key", "owner": "https://gts.example/users/maya", "publicKeyPem": "\#(pem)"},
    "published": "2024-05-06T07:08:09.123Z", "summary": "", "tag": [], "type": "Person", "url": "https://gts.example/@maya",
    "attachment": {"name": "Pronouns", "type": "PropertyValue", "value": "she/her"}
  }
  """#

  private static let pixelfed = #"""
  {
    "@context": ["https://w3id.org/security/v1", "https://www.w3.org/ns/activitystreams", {"toot": "http://joinmastodon.org/ns#"}],
    "id": "https://pixelfed.example/users/maya", "type": "Person", "following": "https://pixelfed.example/users/maya/following",
    "followers": "https://pixelfed.example/users/maya/followers", "inbox": "https://pixelfed.example/users/maya/inbox",
    "outbox": "https://pixelfed.example/users/maya/outbox", "preferredUsername": "maya", "name": "Maya", "summary": null,
    "url": "https://pixelfed.example/maya", "manuallyApprovesFollowers": false, "indexable": true, "published": "2021-01-01T00:00:00Z",
    "publicKey": {"id": "https://pixelfed.example/users/maya#main-key", "owner": "https://pixelfed.example/users/maya", "publicKeyPem": "\#(pem)"},
    "icon": {"type": "Image", "mediaType": "image/jpeg", "url": "https://pixelfed.example/storage/avatars/maya.jpg"},
    "endpoints": {"sharedInbox": "https://pixelfed.example/f/inbox"}
  }
  """#

  private static let lemmy = #"""
  {
    "@context": ["https://join-lemmy.org/context.json", "https://www.w3.org/ns/activitystreams"],
    "type": "Person", "id": "https://lemmy.example/u/maya", "preferredUsername": "maya",
    "inbox": "https://lemmy.example/u/maya/inbox", "outbox": "https://lemmy.example/u/maya/outbox",
    "publicKey": {"id": "https://lemmy.example/u/maya#main-key", "owner": "https://lemmy.example/u/maya", "publicKeyPem": "\#(pem)"},
    "endpoints": {"sharedInbox": "https://lemmy.example/inbox"}, "published": "2023-06-07T08:09:10.123456Z"
  }
  """#

  private func decode(_ document: String) throws -> APMastodonProfile {
    try JSONDecoder().decode(APMastodonProfile.self, from: Data(document.utf8))
  }

  // MARK: Tests
  func testEveryServersActor() throws {
    let expected: [(document: String, id: String, key: String, sharedInbox: String, name: String, icon: String?)] = [
      (Self.mastodon, "https://mastodon.example/users/maya", "#main-key", "https://mastodon.example/inbox", "Maya :blob:", "https://files.example/maya.jpg"),
      (Self.misskey, "https://misskey.example/users/9abc", "#main-key", "https://misskey.example/inbox", "", "https://misskey.example/avatar.webp"),
      (Self.akkoma, "https://akkoma.example/users/maya", "#main-key", "https://akkoma.example/inbox", "Maya", "https://akkoma.example/media/maya.png"),
      (Self.goToSocial, "https://gts.example/users/maya", "/main-key", "https://gts.example/users/maya/inbox", "Maya", nil),
      (Self.pixelfed, "https://pixelfed.example/users/maya", "#main-key", "https://pixelfed.example/f/inbox", "Maya", "https://pixelfed.example/storage/avatars/maya.jpg"),
      (Self.lemmy, "https://lemmy.example/u/maya", "#main-key", "https://lemmy.example/inbox", "", nil)
    ]

    for actor in expected {
      let profile = try decode(actor.document)
      XCTAssertEqual(profile.id, actor.id)
      XCTAssertEqual(profile.inbox, "\(actor.id)/inbox")
      XCTAssertEqual(profile.preferredUsername, "maya", actor.id)
      XCTAssertEqual(profile.publicKey.id, "\(actor.id)\(actor.key)")
      XCTAssertEqual(profile.publicKey.owner, actor.id)
      XCTAssertFalse(profile.publicKey.publicKeyPem.isEmpty, actor.id)
      XCTAssertEqual(profile.endpoints.sharedInbox, actor.sharedInbox)
      XCTAssertEqual(profile.name, actor.name, actor.id)
      XCTAssertEqual(profile.icon?.url, actor.icon, actor.id)
    }

    XCTAssertEqual(try decode(Self.lemmy).url, "https://lemmy.example/u/maya")
    XCTAssertEqual(try decode(Self.goToSocial).attachment.map(\.value), ["she/her"])
  }

  func testTags() throws {
    let tags = try XCTUnwrap(try decode(Self.mastodon).tag)
    XCTAssertEqual(tags.map(\.type), ["Hashtag", "Emoji"])
    XCTAssertEqual(tags.map(\.id), ["https://mastodon.example/tags/ceramics", "https://mastodon.example/emojis/1"])
    XCTAssertEqual(tags.map(\.updated), [nil, Date(timeIntervalSince1970: 1_675_397_106)])
    XCTAssertEqual(tags.last?.icon?.url, "https://files.example/blob.png")
    XCTAssertNil(try decode(Self.lemmy).tag)
  }

  func testAProfileSurvivesTheCache() throws {
    for document in [Self.mastodon, Self.misskey, Self.akkoma, Self.goToSocial, Self.pixelfed, Self.lemmy] {
      let profile = try decode(document)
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
