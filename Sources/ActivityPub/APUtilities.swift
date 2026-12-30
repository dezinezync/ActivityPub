//
//  APUtilities.swift
//  
//
//  Created by Nikhil Nigade on 28/10/24.
//

import Foundation
import NIOHTTP1
import NIOCore

/// Fetches the actor profile given the actor URL.
///
/// Use this for an account somebody names by its handle or its page. To find the key of a request's
/// signer, use ``APAuthenticator``, which fetches the key's own URL.
///
/// This is a two step process:
/// 1. First, the host's WebFinger is asked for the account, at its well-known URL. Only when that
///    fails is the host's host-meta read, in case its WebFinger is somewhere else.
/// 2. Then the actor that WebFinger names is fetched.
///
/// Every one of these URLs goes through ``APOutboundURLGuard`` before it is requested, and the
/// profile has to carry the `id` it was looked up by: a document can claim any `id`, so one that
/// names another actor is refused.
/// - Parameters:
///   - actorURL: the URL to the actor
///   - client: an instance conforming to `APNetworkingRequest` to use for making external requests.
///   - decoder: the decoder to use for the response, uses `JSONDecoder` by default.
///   - cacheProvider: optional cache provider
/// - Returns: instance of an `APPublicActor` which has `instance.publicKey`
public func fetchActorProfile(from actorURL: URL, using req: APNetworkingRequest, decoder: JSONDecoder? = nil, cacheProvider: APCacheProvider?) async throws -> (any APPublicActor) {
  // We allow this to throw and not catch it as this can fail, but the rest of our routine can continue
  if let cached = try? await cacheProvider?.getCachedActorProfile(for: actorURL.absoluteString) {
    return cached
  }
  
  let allowInsecure = req.allowsInsecureRequests
  
  try APOutboundURLGuard.validate(actorURL, allowInsecure: allowInsecure)
  
  // Strip the prefixed "@" if one exists else some server implementations may respond with a 404 response
  guard let hostScheme = actorURL.scheme,
        let hostHost = actorURL.host,
        let actorName = actorURL.path.split(separator: "/").last?.replacingOccurrences(of: "@", with: ""),
        !actorName.isEmpty else {
    throw APAbortError(.badRequest, reason: "Invalid actor URL")
  }
  
  let port = actorURL.port ?? 443
  let origin = port == 80 || port == 443 ? "\(hostScheme)://\(hostHost)" : "\(hostScheme)://\(hostHost):\(port)"
  let decoderToUse = decoder ?? JSONDecoder()
  let profilePath: String
  
  do {
    profilePath = try await webFingerActor("\(origin)/.well-known/webfinger?resource=", account: "\(actorName)@\(hostHost)", using: req, decoder: decoderToUse)
  }
  catch {
    // What is wrong with the well-known URL matters more than a missing host-meta, which most
    // servers no longer have
    guard let base = try? await webFingerBase(of: origin, using: req), base != "\(origin)/.well-known/webfinger?resource=" else {
      throw error
    }
    
    profilePath = try await webFingerActor(base, account: "\(actorName)@\(hostHost)", using: req, decoder: decoderToUse)
  }
  
  req.logger.info("Fetching actor profile for \(profilePath)")
  
  let actor = try await lookingUp {
    try await APSignerKey.actor(at: profilePath, using: req, decoder: decoderToUse)
  }
  
  // We allow this to throw and not catch it as this can fail, but our overall routine has completed successfully
  try? await cacheProvider?.cacheActorProfile(profile: actor, uri: actorURL.absoluteString)
  
  return actor
}

/// Asks a WebFinger for an account.
/// - Parameters:
///   - base: the WebFinger's URL, up to the value of its `resource`.
///   - account: `name@host`.
/// - Returns: the URL of the account's actor.
private func webFingerActor(_ base: String, account: String, using req: APNetworkingRequest, decoder: JSONDecoder) async throws -> String {
  guard let url = URL(string: "\(base)acct:\(account)") else {
    throw APAbortError(.badRequest, reason: "Failed to form the WebFinger URL of \(account)")
  }
  
  try APOutboundURLGuard.validate(url, allowInsecure: req.allowsInsecureRequests)
  
  req.logger.info("WebFinger: \(url)")
  
  let (response, body) = try await req.get(url, headers: HTTPHeaders([
    ("Accept", "application/jrd+json, application/json")
  ]))
  
  guard (200...299).contains(response.status.code), let body else {
    throw APAbortError(response.status.code < 300 ? .badGateway : response.status, reason: "WebFinger does not know \(account)")
  }
  
  try APJSONValue.checkDepth(of: body.readableBytesView)
  
  guard let actorURL = try decoder.decode(APWebFingerProfile.self, from: body).actorURL else {
    throw APAbortError(.notFound, reason: "WebFinger has no ActivityPub actor for \(account)")
  }
  
  return actorURL
}

/// Reads where a host's WebFinger is from its host-meta.
/// - Returns: the WebFinger's URL, up to the value of its `resource`.
private func webFingerBase(of origin: String, using req: APNetworkingRequest) async throws -> String {
  let url = try APOutboundURLGuard.validate("\(origin)/.well-known/host-meta", allowInsecure: req.allowsInsecureRequests)
  let (response, body) = try await req.get(url, headers: HTTPHeaders([]))
  
  guard (200...299).contains(response.status.code), let body else {
    throw APAbortError(.badRequest, reason: "\(origin) has no host-meta")
  }
  
  // Since we expect a very strict format here, we forego implementing
  // an XMLParser and use a simple regular expression to extract the URL.
  let document = String(buffer: body)
  
  guard let expression = try? NSRegularExpression(pattern: #"<Link\s[^<>]*template="([^"<>]+\?resource=)\{uri\}""#),
        let match = expression.firstMatch(in: document, range: NSRange(document.startIndex..., in: document)),
        let range = Range(match.range(at: 1), in: document) else {
    throw APAbortError(.internalServerError, reason: "The host-meta of \(origin) names no WebFinger")
  }
  
  return String(document[range])
}

/// Fetches an actor's profile from the actor's own URL, without WebFinger.
///
/// Use this when you have the actor's `id`, from an object's `attributedTo` for one.
/// ``fetchActorProfile(from:using:decoder:cacheProvider:)`` takes the account's name from the end of
/// its URL, and on many servers that is not where the name is.
///
/// The URL may also be the account's page, when its server sends the actor from there. Only documents
/// from the server that `actorURL` names are taken, and only when the actor's `id` is the URL the
/// document came from.
/// - Parameters:
///   - actorURL: the actor's `id`, or its page.
///   - req: makes the requests to the other server, two at most besides redirects.
///   - cacheProvider: optional cache provider
/// - Throws: an ``APAbortError``: 400 when the URL is refused or holds no usable actor, and the other
///   server's own status, or 502 without one, when it could not be fetched.
public func fetchActor(at actorURL: URL, using req: APNetworkingRequest, cacheProvider: APCacheProvider?) async throws -> any APPublicActor {
  let url = actorURL.absoluteString
  
  if let cached = try? await cacheProvider?.getCachedActorProfile(for: url) {
    return cached
  }
  
  let actor = try await lookingUp {
    try await APSignerKey.actor(leadingFrom: url, using: req)
  }
  
  try? await cacheProvider?.cacheActorProfile(profile: actor, uri: url)
  
  return actor
}

/// Runs a request for an account that somebody named, and gives its errors a status that fits.
///
/// Where a signature is checked, a document that proves nothing means 401. Here nobody has to prove
/// anything: the account is just not there.
private func lookingUp(_ body: () async throws -> any APPublicActor) async throws -> any APPublicActor {
  do {
    return try await body()
  }
  catch let error as APAbortError where error.status == .unauthorized {
    throw APAbortError(.badRequest, reason: error.reason)
  }
  catch let error as APKeyUnavailableError {
    throw APAbortError(error.status ?? .badGateway, reason: error.description)
  }
}

/// Reads an actor document: an ``APActor`` when it has everything one has, and otherwise an
/// ``APMastodonProfile``, which takes any server's actor.
func decodeActorProfile(from data: ByteBuffer, using decoder: JSONDecoder) throws -> any APPublicActor {
  try APJSONValue.checkDepth(of: data.readableBytesView)
  
  do {
    return try decoder.decode(APActor.self, from: data)
  }
  catch is DecodingError {
    return try decoder.decode(APMastodonProfile.self, from: data)
  }
}
