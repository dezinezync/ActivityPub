//
//  APNetworking.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 13/07/25.
//

import Foundation
import NIOHTTP1
import NIOCore
import NIOFoundationCompat
import Logging
import Vapor

// MARK: - Content
@available(*, deprecated, message: "Nothing takes one. It will be removed")
public protocol APNetworkingContent {
  var body: Data? { get }
}

// MARK: - Request
public protocol APNetworkingRequest {
  var method: HTTPMethod { get set }
  
  /// The request target as it arrived: the path with its percent-encoding, and the query if there is one.
  ///
  /// ``APAuthenticator`` checks the signature against it, so do not decode it or build it again. The
  /// `url` of a Vapor `Request` is right.
  var uri: CustomStringConvertible { get set }
  
  /// ``uri`` as a URL. Its `path` is decoded, so signatures are not checked against it.
  var resourceURL: URL? { get }
  
  var headers: HTTPHeaders { get set }
  
  var logger: Logger { get }
  
  /// The raw bytes of the request's body, exactly as they were received, or `nil` when it has none.
  ///
  /// ``APAuthenticator`` checks the `Digest` header against them, so they have to be complete:
  /// collect a streamed body before authenticating the request.
  var bodyData: Data? { get }
  
  /// Whether requests made with this instance may use `http` as well as `https`.
  ///
  /// `false` unless the conforming type says otherwise. Only ever return `true` in development.
  /// See ``APOutboundURLGuard``.
  var allowsInsecureRequests: Bool { get }
  
  // MARK: Network Request
  func get(_ url: CustomStringConvertible, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?)
  
  /// Fetches a document that only the host of `url` can vouch for: an actor, or its key.
  ///
  /// Implement this when your client follows redirects. Follow them only on the same host, throw an
  /// `APAbortError` for any other, and return the URL the document finally came from. The default
  /// calls ``get(_:headers:)`` and returns `url`, which is right only for a client that follows
  /// none.
  func getFromHost(of url: URL, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?, URL)
  
  func post<C>(_ url: CustomStringConvertible, headers: HTTPHeaders, body: C, contentType: HTTPMediaType) async throws -> (APNetworkingResponse, ByteBuffer?) where C: APContent
  
  /// Sends `data` as it is, with `headers` as they are.
  ///
  /// ``APFederationHost`` delivers signed activities with it. Their signature covers the bytes of the
  /// body, the host and the path, so do not encode the body again or change a header.
  ///
  /// There is no default, because only you know which client may talk to other servers. Give this the
  /// protection your other `post` has: check the URL with ``APOutboundURLGuard`` or your own rules, and
  /// use a client that follows no redirects. Vapor's `client` follows them unless you configure it
  /// not to, to addresses that nobody checked. Return a redirect as the response.
  func post(_ url: CustomStringConvertible, headers: HTTPHeaders, data: Data) async throws -> (APNetworkingResponse, ByteBuffer?)
  
  // MARK: Encoding Data
  var contentType: HTTPMediaType? { get }

  func encode<C: Content>(_ content: C, as contentType: HTTPMediaType) throws
}

public extension APNetworkingRequest {
  var allowsInsecureRequests: Bool {
    false
  }
  
  func getFromHost(of url: URL, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?, URL) {
    let (response, body) = try await get(url, headers: headers)
    return (response, body, url)
  }
}

// MARK: - Response

public protocol APNetworkingResponse {
  var status: HTTPResponseStatus { get }
  var headers: HTTPHeaders { get }
  var contentType: HTTPMediaType { get }
}
