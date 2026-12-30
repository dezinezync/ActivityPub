//
//  APFederationHostTests.swift
//  ActivityPub
//
//  Signing deliveries, which answers to one count as success, and what an edited post looks like.
//  Created 2026-12-30.
//

import Foundation
import Logging
import NIOConcurrencyHelpers
import NIOCore
import NIOHTTP1
import Vapor
import XCTest
import _CryptoExtras
@testable import ActivityPub

/// Keeps what is logged.
private struct LevelLog: LogHandler {
  let levels: NIOLockedValueBox<[Logger.Level]>
  var lines: NIOLockedValueBox<[String]>? = nil
  var metadata: Logger.Metadata = [:]
  var logLevel: Logger.Level = .trace

  subscript(metadataKey key: String) -> Logger.Metadata.Value? {
    get { metadata[key] }
    set { metadata[key] = newValue }
  }

  func log(level: Logger.Level, message: Logger.Message, metadata: Logger.Metadata?, source: String, file: String, function: String, line: UInt) {
    levels.withLockedValue { $0.append(level) }
    lines?.withLockedValue { $0.append(message.description) }
  }
}

private struct Answer: APNetworkingResponse {
  let status: HTTPResponseStatus
  let headers: HTTPHeaders = [:]
  let contentType: HTTPMediaType = .plainText
}

/// One delivery, as it would be sent.
private struct Sent: Sendable {
  let url: String
  let headers: HTTPHeaders
  let body: Data
}

/// Answers every delivery with one status.
private struct AnsweringRequest: APNetworkingRequest {
  let status: HTTPResponseStatus
  let logger: Logger
  var method: HTTPMethod = .POST
  var uri: CustomStringConvertible = "/"
  var headers: HTTPHeaders = [:]
  let resourceURL: URL? = nil
  let bodyData: Data? = nil
  let contentType: HTTPMediaType? = nil
  let sent = NIOLockedValueBox<[Sent]>([])

  func get(_ url: CustomStringConvertible, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?) {
    (Answer(status: .notFound), nil)
  }

  func post<C>(_ url: CustomStringConvertible, headers: HTTPHeaders, body: C, contentType: HTTPMediaType) async throws -> (APNetworkingResponse, ByteBuffer?) where C: APContent {
    XCTFail("A signed activity has to be sent as the bytes that were signed")
    return (Answer(status: .internalServerError), nil)
  }

  func post(_ url: CustomStringConvertible, headers: HTTPHeaders, data: Data) async throws -> (APNetworkingResponse, ByteBuffer?) {
    sent.withLockedValue { $0.append(Sent(url: url.description, headers: headers, body: data)) }
    return (Answer(status: status), ByteBuffer(string: "a private answer"))
  }

  func encode<C: Content>(_ content: C, as contentType: HTTPMediaType) throws { }
}

final class APFederationHostTests: XCTestCase {
  func testAnyAnswerInTheTwoHundredsIsSuccess() async throws {
    let inbox = try XCTUnwrap(URL(string: "https://remote.example/inbox"))

    for (status, isSuccess) in [(HTTPResponseStatus.ok, true), (.created, true), (.accepted, true), (.noContent, true), (.found, false), (.forbidden, false), (.badGateway, false)] {
      let levels = NIOLockedValueBox<[Logger.Level]>([])
      let logger = Logger(label: "test") { _ in LevelLog(levels: levels) }
      try await APFederationHost().notify(remote: inbox, headers: [:], body: Data("{}".utf8), request: AnsweringRequest(status: status, logger: logger))

      XCTAssertEqual(levels.withLockedValue { $0.allSatisfy { $0 == .info } }, isSuccess, "\(status)")
    }
  }

  /// An activity that encodes to something else each time, as one with a set in it may.
  private struct Unstable: APActivityResponse {
    var context = ["https://www.w3.org/ns/activitystreams"]
    let id = "https://here.example/1"
    let type = APActivity.ActivityType.accept
    let actor = "https://here.example/u"
    let object = Either<ActivityObject, URL>.left(ActivityObject(id: "https://remote.example/1", type: .follow, actor: "https://remote.example/u", object: "https://here.example/u"))

    private enum CodingKeys: String, CodingKey {
      case id, nonce
    }

    init() { }

    init(from decoder: any Decoder) throws {
      self.init()
    }

    func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id, forKey: .id)
      try container.encode(UUID().uuidString, forKey: .nonce)
    }
  }

  func testTheBytesThatAreSignedAreSent() async throws {
    let keys = try ActivityPubKeyManager.generateRSAKeyPair()
    let lines = NIOLockedValueBox<[String]>([])
    let logger = Logger(label: "test") { _ in LevelLog(levels: NIOLockedValueBox([]), lines: lines) }
    let request = AnsweringRequest(status: .forbidden, logger: logger)
    let inboxes = try ["https://remote.example/inbox", "https://other.example/inbox", "http://plain.example/inbox", "https://127.0.0.1/inbox", "https://remote.example"].map { try XCTUnwrap(URL(string: $0)) }

    try await APFederationHost().federate(object: Unstable(), to: inboxes, actorKeyId: "https://here.example/u#main-key", actorPrivateKey: keys.privateKey, request)

    let sent = request.sent.withLockedValue { $0 }
    XCTAssertEqual(sent.map(\.url), ["https://remote.example/inbox", "https://other.example/inbox"])
    XCTAssertEqual(Set(sent.map(\.body)).count, 1)

    for delivery in sent {
      XCTAssertEqual(delivery.headers.first(name: "Digest"), APRequestSigner.digest(of: delivery.body))
      let url = try XCTUnwrap(URL(string: delivery.url))
      XCTAssertTrue(try verifies(delivery.headers, target: url.path, publicKey: keys.publicKey), delivery.url)
    }

    let log = lines.withLockedValue { $0.joined(separator: "\n") }
    XCTAssertFalse(log.contains("a private answer"), log)

    for header in ["Signature", "Digest"] {
      let value = try XCTUnwrap(sent.first?.headers.first(name: header))
      XCTAssertFalse(log.contains(value), log)
    }
  }

  /// Checks a signature as another server does, from the headers alone.
  private func verifies(_ headers: HTTPHeaders, target: String, publicKey: String) throws -> Bool {
    let signature = try APSignatureHeader(try XCTUnwrap(headers.first(name: "Signature")))
    let lines = try signature.headers.map { name in
      name == "(request-target)" ? "\(name): post \(target)" : "\(name): \(try XCTUnwrap(headers.first(name: name)))"
    }

    return try _RSA.Signing.PublicKey(pemRepresentation: publicKey).isValidSignature(
      _RSA.Signing.RSASignature(rawRepresentation: try XCTUnwrap(Data(base64Encoded: signature.signature))),
      for: Data(lines.joined(separator: "\n").utf8),
      padding: .insecurePKCS1v1_5
    )
  }

  func testWhatASignatureCovers() throws {
    let keys = try ActivityPubKeyManager.generateRSAKeyPair()
    let signer = try APRequestSigner(keyID: "https://here.example/u#main-key", privateKeyPem: keys.privateKey)
    let date = Date(timeIntervalSince1970: 1_798_625_472)

    for (url, target, host) in [
      ("https://remote.example/inbox", "/inbox", "remote.example"),
      ("https://Remote.example:443/inbox", "/inbox", "remote.example"),
      ("http://remote.example:80/inbox", "/inbox", "remote.example"),
      ("https://remote.example:8443/inbox", "/inbox", "remote.example:8443"),
      ("https://remote.example/a/inbox?user=maya%20b", "/a/inbox?user=maya%20b", "remote.example"),
      ("https://remote.example/users/maya%20b/inbox", "/users/maya%20b/inbox", "remote.example")
    ] {
      let headers = try signer.headers(forPosting: Data("{}".utf8), to: try XCTUnwrap(URL(string: url)), at: date)
      XCTAssertEqual(headers.first(name: "Host"), host, url)
      XCTAssertEqual(headers.first(name: "Date"), "Wed, 30 Dec 2026 10:11:12 GMT", url)
      XCTAssertEqual(headers.first(name: "Digest"), "SHA-256=RBNvo1WzZ4oRRq0W9+hknpT7T8If536DEMBg9hyq/4o=", url)
      XCTAssertEqual(headers.first(name: "Content-Type"), ACTIVITY_JSON_HEADER, url)
      XCTAssertEqual(try APSignatureHeader(try XCTUnwrap(headers.first(name: "Signature"))).keyID, "https://here.example/u#main-key")
      XCTAssertTrue(try verifies(headers, target: target, publicKey: keys.publicKey), url)
    }
  }

  func testAnUpdateIsReadWithItsDate() throws {
    let json = #"{"id":"https://a.example/1#updates/1","type":"Update","actor":"https://a.example/u","object":{"id":"https://a.example/1","type":"Note","updated":"2026-12-30T10:00:00Z"}}"#
    let activity = try JSONDecoder().decode(APActivity.self, from: Data(json.utf8))
    XCTAssertEqual(activity.type, .update)

    guard case .left(let note) = activity.object else {
      return XCTFail("Expected the note")
    }

    XCTAssertEqual(note.updated, ISO8601DateFormatter().date(from: "2026-12-30T10:00:00Z"))
  }
}
