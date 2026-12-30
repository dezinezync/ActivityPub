//
//  APActivityDecodingTests.swift
//  ActivityPub
//
//  Reading the activities of other server software: every shape a property may have.
//  Created 30/12/26.
//

import XCTest
@testable import ActivityPub

final class APActivityDecodingTests: XCTestCase {
  private static let maya = "https://remote.example/users/maya"

  private func decode(_ json: String) throws -> APActivity {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(APActivity.self, from: Data(json.utf8))
  }

  /// An activity by maya with `object`, which is JSON, and `properties` beside it.
  private func activity(_ type: String = "Create", object: String, _ properties: String = "") throws -> APActivity {
    try decode(#"{"id":"\#(Self.maya)/activities/1","type":"\#(type)","actor":"\#(Self.maya)","object":\#(object)\#(properties)}"#)
  }

  /// A note with `properties`, inside a `Create`.
  private func note(_ properties: String) throws -> APActivity.Object {
    guard case .left(let object) = try activity(object: #"{"id":"\#(Self.maya)/notes/1","type":"Note",\#(properties)}"#).object else {
      throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The note did not decode as an object"))
    }

    return object
  }

  // MARK: The object
  func testAnObjectIsToldApartByWhatItIs() throws {
    let url = "https://incise.app/posts/42"

    for object in [#""\#(url)""#, #"["\#(url)"]"#, #"[null, 4, {"name":"nothing"}, "\#(url)"]"#, #"{"id":"\#(url)"}"#, #"{"id":"\#(url)","type":"Article"}"#] {
      guard case .right(.right(let decoded)) = try activity("Like", object: object).object else {
        XCTFail("\(object) is not a URL")
        continue
      }

      XCTAssertEqual(decoded.absoluteString, url, object)
    }

    for object in [#"{"id":"\#(url)","type":"Tombstone"}"#, #"[{"id":"\#(url)","type":["Tombstone"],"atomUri":4}]"#] {
      guard case .right(.left(let tombstone)) = try activity("Delete", object: object).object else {
        XCTFail("\(object) is not a tombstone")
        continue
      }

      XCTAssertEqual(tombstone.id, url)
      XCTAssertEqual(tombstone.type, .tombstone)
    }

    // An actor has no model here, and a deletion that carries one has to name it all the same
    let person = #"{"id":"\#(Self.maya)","type":"Person","preferredUsername":"maya","inbox":"\#(Self.maya)/inbox","publicKey":{}}"#

    guard case .right(.right(let deleted)) = try activity("Delete", object: person).object else {
      return XCTFail("A person is not a URL")
    }

    XCTAssertEqual(deleted.absoluteString, Self.maya)

    guard case .left(let follow) = try activity("Undo", object: #"{"type":"Follow","actor":{"id":"\#(Self.maya)"},"object":["https://incise.app/ap/owner"]}"#).object else {
      return XCTFail("A follow without an id is not an object")
    }

    XCTAssertEqual(follow.id, "")
    XCTAssertEqual(follow.actor?.absoluteString, Self.maya)
    XCTAssertEqual(follow.object?.absoluteString, "https://incise.app/ap/owner")
  }

  func testWhatAnActivityCannotDoWithout() {
    XCTAssertThrowsError(try activity(object: "null"))
    XCTAssertThrowsError(try activity(object: "4"))
    XCTAssertThrowsError(try activity(object: "[]"))
    XCTAssertThrowsError(try activity(object: "{}"))
    XCTAssertThrowsError(try activity("Flag", object: #""https://incise.app/posts/42""#))
    XCTAssertThrowsError(try decode(#"{"type":"Like","actor":"\#(Self.maya)","object":"https://incise.app/posts/42"}"#))
    XCTAssertThrowsError(try decode(#"{"id":"https://remote.example/1","type":"Like","object":"https://incise.app/posts/42"}"#))
  }

  // MARK: Its properties
  func testOnePropertyInEveryShape() throws {
    let url = "https://incise.app/posts/42"
    let one = #""\#(url)""#
    let object = #"{"id":"\#(url)","type":"Note","url":"https://incise.app/other"}"#
    let link = #"{"type":"Link","href":"\#(url)"}"#

    for shape in [one, "[\(one)]", object, "[\(object)]", "[null, 4, \(one)]"] {
      XCTAssertEqual(try note(#""inReplyTo":\#(shape)"#).inReplyTo, url, shape)
      XCTAssertEqual(try note(#""attributedTo":\#(shape)"#).attributedTo?.absoluteString, url, shape)
      XCTAssertEqual(try note(#""to":\#(shape)"#).to?.map(\.absoluteString), [url], shape)
      XCTAssertEqual(try note(#""cc":\#(shape)"#).cc?.map(\.absoluteString), [url], shape)
      XCTAssertEqual(try activity(object: one, #","to":\#(shape),"cc":\#(shape)"#).to?.map(\.absoluteString), [url], shape)
    }

    for shape in [one, "[\(one)]", link, #"[{"type":"Link"}, \#(link)]"#] {
      XCTAssertEqual(try note(#""url":\#(shape)"#).url?.absoluteString, url, shape)
    }

    let tag = #"{"type":"Mention","href":"\#(url)","name":"@owner"}"#
    let attachment = #"{"type":"Document","mediaType":"image/png","url":"\#(url)"}"#

    for shape in [tag, "[\(tag)]", #"["owner", {"type":"Emoji","name":":blob:"}, \#(tag)]"#] {
      XCTAssertEqual(try note(#""tag":\#(shape)"#).tag?.map(\.name), ["@owner"], shape)
    }

    for shape in [attachment, "[\(attachment)]", #"["x", {"type":"Document"}, \#(attachment)]"#] {
      XCTAssertEqual(try note(#""attachment":\#(shape)"#).attachment?.map(\.url.absoluteString), [url], shape)
    }
  }

  func testAPropertyOfNoUseIsNil() throws {
    let fields = ["inReplyTo", "attributedTo", "to", "cc", "url", "tag", "attachment", "content", "summary", "published", "sensitive", "contentMap", "replies"]

    for value in ["null", "4", "{}", #"{"nothing":true}"#, "[4]"] {
      let note = try note(fields.map { #""\#($0)":\#(value)"# }.joined(separator: ","))
      XCTAssertNil(note.inReplyTo, value)
      XCTAssertNil(note.attributedTo, value)
      XCTAssertNil(note.to, value)
      XCTAssertNil(note.cc, value)
      XCTAssertNil(note.url, value)
      XCTAssertNil(note.tag, value)
      XCTAssertNil(note.attachment, value)
      XCTAssertNil(note.content, value)
      XCTAssertNil(note.published, value)
      XCTAssertNil(note.replies, value)
    }

    XCTAssertEqual(try note(#""to":[],"content":"<p>x</p>""#).to, [])
    XCTAssertNil(try note(#""content":"<p>x</p>""#).to)
  }

  /// One field that does not decode used to turn a whole note into nothing.
  func testAMastodonNoteKeepsItsWords() throws {
    let activity = try activity(object: #"""
    {
      "id": "https://remote.example/users/maya/statuses/1", "type": "Note", "summary": null, "inReplyTo": "https://incise.app/posts/42",
      "published": "2026-12-30T10:11:12.345Z", "url": "https://remote.example/@maya/1", "attributedTo": "https://remote.example/users/maya",
      "to": "as:Public", "cc": ["https://remote.example/users/maya/followers", "https://incise.app/ap/owner"], "sensitive": false,
      "content": "<p>Lovely :blob:</p>", "contentMap": {"en": "<p>Lovely :blob:</p>"},
      "attachment": [{"type": "Document", "mediaType": "image/jpeg", "url": "https://files.example/1.jpg", "name": null, "blurhash": null, "width": 4}],
      "tag": [
        {"type": "Mention", "href": "https://incise.app/ap/owner", "name": "@owner@incise.app"},
        {"id": "https://remote.example/emojis/1", "type": "Emoji", "name": ":blob:", "icon": {"type": "Image", "url": "https://files.example/blob.png"}}
      ],
      "replies": {"id": "https://remote.example/users/maya/statuses/1/replies", "type": "Collection", "first": {"type": "CollectionPage", "items": []}}
    }
    """#, #","published":"2026-12-30T10:11:12Z","signature":{"type":"RsaSignature2017"}"#)

    guard case .left(let note) = activity.object else {
      return XCTFail("The note did not decode as an object")
    }

    XCTAssertEqual(note.content, "<p>Lovely :blob:</p>")
    XCTAssertEqual(note.to?.map(\.absoluteString), ["as:Public"])
    XCTAssertEqual(note.tag?.map(\.name), ["@owner@incise.app"])
    XCTAssertEqual(note.attachment?.count, 1)
    XCTAssertEqual(try XCTUnwrap(note.published).timeIntervalSince1970, 1_798_625_472.345, accuracy: 0.01)
    XCTAssertNotNil(activity.published)
    XCTAssertNil(activity.signature)
  }

  // MARK: Nesting
  /// Each level used to be looked at twice, and so 30 of them took 2^30 looks, before anyone had
  /// checked a signature.
  func testNestingCostsNoTime() throws {
    func lists(_ count: Int, around value: String) -> String {
      String(repeating: "[", count: count) + value + String(repeating: "]", count: count)
    }

    func objects(_ count: Int, _ key: String) -> String {
      String(repeating: "{\"\(key)\":", count: count) + "\"x\"" + String(repeating: "}", count: count)
    }

    func value(_ json: String) throws -> APJSONValue {
      try JSONDecoder().decode(APJSONValue.self, from: Data(json.utf8))
    }

    let clock = ContinuousClock()
    let time = try clock.measure {
      for depth in [5, 30] {
        for json in [lists(depth, around: "\"x\""), objects(depth, "url"), objects(depth, "href"), objects(depth, "id"), lists(depth - 1, around: "{\"url\":\"x\"}")] {
          let value = try value(json)
          XCTAssertNil(value.text, json)
          XCTAssertNil(value.link, json)
          XCTAssertEqual(value.texts, [], json)
          XCTAssertEqual(value.identifiers, [], json)
        }
      }

      let deep = lists(30, around: "\"x\"")
      let envelope = try APActivityEnvelope(body: Data(#"{"id":\#(deep),"type":\#(deep),"actor":\#(deep),"object":\#(deep)}"#.utf8))
      XCTAssertNil(envelope.id)
      XCTAssertNil(envelope.type)
      XCTAssertNil(envelope.actor)

      let names = ["summary", "inReplyTo", "published", "url", "attributedTo", "to", "cc", "atomUri", "content", "tag", "attachment", "actor", "object"]
      let note = try note(names.map { "\"\($0)\":\(lists(28, around: "\"x\""))" }.joined(separator: ","))
      XCTAssertNil(note.content)
      XCTAssertNil(note.url)
    }

    XCTAssertLessThan(time, .milliseconds(500))

    XCTAssertEqual(try value(lists(4, around: "\"x\"")).text, "x")
    XCTAssertEqual(try value(#"[{"type":"Link"},{"url":[{"href":"x"}]}]"#).link, "x")
    XCTAssertEqual(try value(#"[["a"],"b",{"id":["c"]},{"id":""},""]"#).identifiers, ["a", "b", "c"])
  }

  func testADocumentThatIsNestedTooDeeplyIsNotParsed() throws {
    let deep = Data((String(repeating: "[", count: 40) + String(repeating: "]", count: 40)).utf8)
    XCTAssertThrowsError(try APDocument.decode([[Int]].self, from: deep))
    XCTAssertEqual(try APDocument.decode([[Int]].self, from: Data("[[4]]".utf8)), [[4]])
  }

  // MARK: Audience
  func testAnAudienceThatCannotBeReadIsNotTakenForNone() throws {
    for value in ["5", "{}", "[5]", "\"\"", "[{\"name\":\"x\"}]", "true"] {
      for key in ["to", "cc"] {
        XCTAssertTrue(try note("\"\(key)\":\(value)").hasUnreadableAudience, "\(key) \(value)")
        XCTAssertTrue(try activity(object: "\"\(Self.maya)\"", ",\"\(key)\":\(value)").hasUnreadableAudience, "\(key) \(value)")
      }
    }

    for value in ["null", "[]", "\"as:Public\"", "[\"as:Public\"]"] {
      XCTAssertFalse(try note("\"cc\":\(value)").hasUnreadableAudience, value)
    }

    XCTAssertFalse(try note("\"content\":\"x\"").hasUnreadableAudience)
    let encoded = try JSONEncoder().encode(try note("\"to\":5"))
    XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("hasUnreadableAudience"))
  }

  func testAPostIsReadWhateverItsContextIs() throws {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    func post(_ properties: String) throws -> APPost {
      try decoder.decode(APPost.self, from: Data(#"{"id":"\#(Self.maya)/notes/1","type":"Note","url":"\#(Self.maya)/1","attributedTo":"\#(Self.maya)","content":"x","published":"2026-12-30T10:00:00Z","attachment":[],"replies":{"id":"\#(Self.maya)/notes/1/replies","type":"Collection","first":{"type":"CollectionPage","next":"\#(Self.maya)/notes/1/replies?page=1","partOf":"\#(Self.maya)/notes/1/replies","items":[]}}\#(properties)}"#.utf8))
    }

    XCTAssertNil(try post("").context)

    for context in ["null", "5", "{}", "[]", "[5]", #"{"@vocab":"https://www.w3.org/ns/activitystreams"}"#, #"["https://www.w3.org/ns/activitystreams",{"toot":"http://joinmastodon.org/ns#","focalPoint":{"@container":"@list","@id":"toot:focalPoint"}}]"#] {
      XCTAssertEqual(try post(#","@context":\#(context)"#).content, "x", context)
    }

    guard case .left("https://www.w3.org/ns/activitystreams") = try post(#","@context":"https://www.w3.org/ns/activitystreams""#).context else {
      return XCTFail("A context in the plain form is read")
    }

    let odd = try post(#","to":"as:Public","cc":5,"contentMap":[],"sensitive":"no""#)
    XCTAssertNil(odd.to)
    XCTAssertNil(odd.sensitive)
    XCTAssertEqual(try post(#","to":["\#(Self.maya)"]"#).to?.count, 1)
  }

  func testAnActivitySurvivesItsOwnEncoding() throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let url = try XCTUnwrap(URL(string: Self.maya))
    let note = APActivity.Object(id: "\(Self.maya)/notes/1", type: .note, inReplyTo: "https://incise.app/posts/42", published: Date(timeIntervalSince1970: 1_000), attributedTo: url, to: [url], content: "<p>x</p>")
    let original = APActivity(id: "\(Self.maya)/1", type: .create, actor: url, published: Date(timeIntervalSince1970: 1_000), to: [url], object: .left(note))
    let copy = try decode(String(decoding: try encoder.encode(original), as: UTF8.self))

    guard case .left(let copied) = copy.object else {
      return XCTFail("The note did not decode as an object")
    }

    XCTAssertEqual(copy.id, original.id)
    XCTAssertEqual(copy.published, original.published)
    XCTAssertEqual(copied.inReplyTo, note.inReplyTo)
    XCTAssertEqual(copied.published, note.published)
    XCTAssertEqual(copied.to, note.to)
  }
}
