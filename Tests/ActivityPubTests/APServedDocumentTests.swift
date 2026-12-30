//
//  APServedDocumentTests.swift
//  ActivityPub
//
//  What the package's models and middleware send: media types, collections and their pages, contexts,
//  and which clients get a document.
//  Created 30/12/26.
//

import Vapor
import XCTest
@testable import ActivityPub

final class APServedDocumentTests: XCTestCase {
  private func url(_ string: String) throws -> URL {
    try XCTUnwrap(URL(string: string))
  }
  
  private func json(_ value: some Encodable) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
  }
  
  func testMediaTypes() throws {
    let types = [
      "jpg": "image/jpeg", "JPG": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif",
      "webp": "image/webp", "avif": "image/avif", "heic": "image/heic", "svg": "image/svg+xml", "mp4": "video/mp4", "mov": "video/quicktime"
    ]
    
    for (pathExtension, type) in types {
      XCTAssertEqual(APMediaType.type(of: try url("https://files.example/a.\(pathExtension)?w=400")), type)
    }
    
    XCTAssertNil(APMediaType.type(of: try url("https://files.example/a")))
    XCTAssertNil(APMediaType.type(of: try url("https://files.example/a.exe")))
    
    let icon = APActor.Icon(url: try url("https://files.example/avatar/abc?d=retro"))
    XCTAssertEqual(icon.url.absoluteString, "https://files.example/avatar/abc?d=retro")
    XCTAssertEqual(icon.mediaType, "image/jpeg")
  }
  
  func testAttachmentLeavesOutWhatItDoesNotHave() throws {
    let bare = try json(APPost.Attachment(type: "Document", url: url("https://files.example/a"), mediaType: "", name: nil))
    XCTAssertEqual(Set(bare.keys), ["type", "url"])
    
    let full = APPost.Attachment(type: "Document", url: try url("https://files.example/a.jpg"), mediaType: "image/jpeg", name: "A pot", blurhash: "U", width: 40, height: 30)
    XCTAssertEqual(Set(try json(full).keys), ["type", "url", "mediaType", "name", "blurhash", "width", "height"])
    
    let copy = try JSONDecoder().decode(APPost.Attachment.self, from: JSONEncoder().encode(full))
    XCTAssertEqual(copy.width, 40)
    XCTAssertEqual(copy.height, 30)
    
    // A size in another shape does not cost the image
    let odd = try JSONDecoder().decode(APPost.Attachment.self, from: Data(#"{"url":"https://files.example/a.jpg","width":"wide"}"#.utf8))
    XCTAssertNil(odd.width)
  }
  
  func testCollectionAndItsPages() throws {
    let pager = APCollectionPager(id: try url("https://incise.app/ap/maya/followers.json"), totalItems: 81, pageSize: 40)
    let collection = try json(pager.collection)
    
    XCTAssertEqual(collection["@context"] as? String, "https://www.w3.org/ns/activitystreams")
    XCTAssertEqual(collection["type"] as? String, "OrderedCollection")
    XCTAssertEqual(collection["id"] as? String, "https://incise.app/ap/maya/followers.json")
    XCTAssertEqual(collection["totalItems"] as? Int, 81)
    XCTAssertEqual(collection["first"] as? String, "https://incise.app/ap/maya/followers.json?page=1")
    XCTAssertEqual(collection["last"] as? String, "https://incise.app/ap/maya/followers.json?page=3")
    XCTAssertNil(collection["orderedItems"])
    XCTAssertNil(collection["partOf"])
    
    func page(_ number: UInt) throws -> [String: Any] {
      try json(pager.page(number, of: ["https://remote.example/a"]))
    }
    
    let first = try page(1)
    XCTAssertEqual(first["type"] as? String, "OrderedCollectionPage")
    XCTAssertEqual(first["id"] as? String, "https://incise.app/ap/maya/followers.json?page=1")
    XCTAssertEqual(first["partOf"] as? String, "https://incise.app/ap/maya/followers.json")
    XCTAssertEqual(first["next"] as? String, "https://incise.app/ap/maya/followers.json?page=2")
    XCTAssertNil(first["prev"])
    XCTAssertEqual(first["orderedItems"] as? [String], ["https://remote.example/a"])
    
    XCTAssertNotNil(try page(2)["next"])
    XCTAssertNotNil(try page(2)["prev"])
    XCTAssertNil(try page(3)["next"])
    XCTAssertEqual(try page(900)["prev"] as? String, "https://incise.app/ap/maya/followers.json?page=3")
    XCTAssertNil(try page(900)["next"])
  }
  
  func testLastPage() throws {
    let id = try url("https://incise.app/x")
    
    for (total, last) in [(0, 1), (1, 1), (40, 1), (41, 2), (80, 2), (81, 3)] as [(UInt, UInt)] {
      XCTAssertEqual(APCollectionPager(id: id, totalItems: total, pageSize: 40).lastPage, last, "\(total)")
    }
    
    XCTAssertEqual(APCollectionPager(id: id, totalItems: 1_000, pageSize: 1, maximumPage: 10).lastPage, 10)
  }
  
  func testRepliesReadAsAURLOrAPage() throws {
    let page = #"{"type":"CollectionPage","next":"https://remote.example/r?page=1","partOf":"https://remote.example/r","items":[]}"#
    
    func replies(_ first: String) throws -> APPost.Replies {
      try JSONDecoder().decode(APPost.Replies.self, from: Data(#"{"id":"https://remote.example/r","type":"Collection","first":\#(first)}"#.utf8))
    }
    
    guard case .left(let link) = try replies(#""https://remote.example/r?page=1""#).first else {
      return XCTFail("A URL reads as one")
    }
    
    XCTAssertEqual(link.absoluteString, "https://remote.example/r?page=1")
    
    guard case .right = try replies(page).first else {
      return XCTFail("A page reads as one")
    }
  }
  
  func testContexts() throws {
    let terms = APActorContexts.ContextItem.terms(["manuallyApprovesFollowers": "as:manuallyApprovesFollowers"])
    XCTAssertEqual(try json(terms) as? [String: String], ["manuallyApprovesFollowers": "as:manuallyApprovesFollowers"])
    
    guard case .terms(let copy) = try JSONDecoder().decode(APActorContexts.ContextItem.self, from: Data(#"{"toot":"http://joinmastodon.org/ns#","featured":{"@id":"toot:featured"}}"#.utf8)) else {
      return XCTFail("A few terms read as terms")
    }
    
    XCTAssertEqual(copy, ["toot": "http://joinmastodon.org/ns#"])
    
    // The adopter's own terms, and none of the package's
    XCTAssertEqual(try json(APActorContexts.ContextItem.complex(.init())).count, 0)
    
    let own = try json(APActorContexts.ContextItem.complex(.init(terms: [
      "example": .name("https://example.com/ns#"), "movedTo": .id(.init(id: "as:movedTo")), "focalPoint": .list(.init(id: "example:focalPoint"))
    ])))
    XCTAssertEqual(own["example"] as? String, "https://example.com/ns#")
    XCTAssertEqual(own["movedTo"] as? [String: String], ["@id": "as:movedTo", "@type": "@id"])
    XCTAssertEqual(own["focalPoint"] as? [String: String], ["@id": "example:focalPoint", "@container": "@list"])
    
    XCTAssertEqual(try json(APActivityContexts.ComplexContext.post) as? [String: String], [
      "Hashtag": "as:Hashtag", "sensitive": "as:sensitive", "toot": "http://joinmastodon.org/ns#", "blurhash": "toot:blurhash"
    ])
  }
  
  func testWhoGetsADocument() {
    let documents = [
      "application/activity+json",
      "Application/Activity+JSON; charset=utf-8",
      #"application/ld+json; profile="https://www.w3.org/ns/activitystreams""#,
      #"application/ld+json;profile="https://www.w3.org/ns/activitystreams""#,
      "application/ld+json; profile=https://www.w3.org/ns/activitystreams",
      "application/ld+json; profile='https://www.w3.org/ns/activitystreams'",
      #"application/ld+json; profile="http://www.w3.org/ns/json-ld#compacted https://www.w3.org/ns/activitystreams""#,
      "application/ld+json",
      // Mastodon's
      #"application/activity+json, application/ld+json; profile="https://www.w3.org/ns/activitystreams", text/html;q=0.1"#,
      "text/html;q=0.8, application/activity+json;q=0.9",
      "application/activity+json, */*;q=0.1",
      "application/json, application/activity+json"
    ]
    
    for accept in documents {
      XCTAssertTrue(APAcceptHeader(accept).prefersActivityPub, accept)
      XCTAssertFalse(APAcceptHeader(accept).prefersHTML, accept)
    }
    
    let others = [
      "", "*/*", "application/json", "text/html", "application/jrd+json",
      "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
      "text/html, application/activity+json;q=0.5",
      "application/activity+json;q=0",
      #"application/ld+json; profile="http://iiif.io/api/presentation/3/context.json""#,
      #"text/x; note="application/activity+json, application/activity+json""#
    ]
    
    for accept in others {
      XCTAssertFalse(APAcceptHeader(accept).prefersActivityPub, accept)
    }
    
    XCTAssertTrue(APAcceptHeader("text/html, application/activity+json;q=0.5").prefersHTML)
    XCTAssertFalse(APAcceptHeader("*/*").prefersHTML)
    
    let headers = HTTPHeaders([("Accept", "text/html;q=0.1"), ("Accept", "application/activity+json")])
    XCTAssertTrue(headers.activityPubAccept.prefersActivityPub)
  }
  
  func testMiddlewareMarksOnlyDocuments() async throws {
    struct Answers: AsyncResponder {
      let response: Response
      
      func respond(to request: Request) async throws -> Response {
        response
      }
    }
    
    let app = try await Application.make(.testing)
    
    do {
      func headers(_ status: HTTPResponseStatus, _ type: String?, body: String = "{}") async throws -> HTTPHeaders {
        let headers = type.map { HTTPHeaders([("Content-Type", $0)]) } ?? [:]
        let response = Response(status: status, headers: headers, body: .init(string: body))
        let request = Request(application: app, on: app.eventLoopGroup.next())
        return try await JSONLDContentTypeMiddleware().respond(to: request, chainingTo: Answers(response: response)).headers
      }
      
      for type in ["application/json", "application/json; charset=utf-8", "application/activity+json"] {
        let headers = try await headers(.ok, type)
        XCTAssertEqual(headers[.contentType], [ACTIVITY_JSON_HEADER], type)
        XCTAssertEqual(headers[.vary], ["Accept"], type)
      }
      
      for (status, type) in [(.notFound, "application/json"), (.ok, "text/html"), (.ok, "application/jrd+json"), (.seeOther, "text/plain")] as [(HTTPResponseStatus, String)] {
        let headers = try await headers(status, type)
        XCTAssertEqual(headers[.contentType], [type], "\(status) \(type)")
        XCTAssertEqual(headers[.vary], ["Accept"], "\(status) \(type)")
      }
      
      let untyped = try await headers(.ok, nil)
      XCTAssertEqual(untyped[.contentType], [ACTIVITY_JSON_HEADER])
      let empty = try await headers(.accepted, nil, body: "")
      XCTAssertEqual(empty[.contentType], [])
    }
    catch {
      try await app.asyncShutdown()
      throw error
    }
    
    try await app.asyncShutdown()
  }
}
