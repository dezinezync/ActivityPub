//
//  APFederationHostTests.swift
//  ActivityPub
//
//  Which answers to a delivery count as success, and what an edited post looks like.
//  Created 2026-12-30.
//

import Foundation
import Logging
import NIOConcurrencyHelpers
import NIOCore
import NIOHTTP1
import Vapor
import XCTest
@testable import ActivityPub

/// Keeps the levels of what is logged.
private struct LevelLog: LogHandler {
  let levels: NIOLockedValueBox<[Logger.Level]>
  var metadata: Logger.Metadata = [:]
  var logLevel: Logger.Level = .trace

  subscript(metadataKey key: String) -> Logger.Metadata.Value? {
    get { metadata[key] }
    set { metadata[key] = newValue }
  }

  func log(level: Logger.Level, message: Logger.Message, metadata: Logger.Metadata?, source: String, file: String, function: String, line: UInt) {
    levels.withLockedValue { $0.append(level) }
  }
}

private struct Answer: APNetworkingResponse {
  let status: HTTPResponseStatus
  let headers: HTTPHeaders = [:]
  let contentType: HTTPMediaType = .plainText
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

  func get(_ url: CustomStringConvertible, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?) {
    (Answer(status: .notFound), nil)
  }

  func post<C>(_ url: CustomStringConvertible, headers: HTTPHeaders, body: C, contentType: HTTPMediaType) async throws -> (APNetworkingResponse, ByteBuffer?) where C: APContent {
    (Answer(status: status), nil)
  }

  func encode<C: Content>(_ content: C, as contentType: HTTPMediaType) throws { }
}

final class APFederationHostTests: XCTestCase {
  func testAnyAnswerInTheTwoHundredsIsSuccess() async throws {
    let inbox = try XCTUnwrap(URL(string: "https://remote.example/inbox"))

    for (status, isSuccess) in [(HTTPResponseStatus.ok, true), (.created, true), (.accepted, true), (.noContent, true), (.found, false), (.forbidden, false), (.badGateway, false)] {
      let levels = NIOLockedValueBox<[Logger.Level]>([])
      let logger = Logger(label: "test") { _ in LevelLog(levels: levels) }
      let tombstone = Tombstone(id: "https://here.example/posts/1")

      try await APFederationHost().notify(
        remote: inbox, digest: "", dateHeader: "", signature: "", content: tombstone,
        request: AnsweringRequest(status: status, logger: logger)
      )

      XCTAssertEqual(levels.withLockedValue { $0.allSatisfy { $0 == .info } }, isSuccess, "\(status)")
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
