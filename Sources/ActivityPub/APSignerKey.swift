//
//  APSignerKey.swift
//  ActivityPub
//
//  Finds the public key a request says it was signed with, and the actor it belongs to.
//  Created 30/12/26.
//

import Foundation
import NIOCore
import NIOHTTP1

/// The key's document could not be fetched: its server answered with an error, or not at all.
///
/// This is not the same as a document that was fetched and refused. The actor may be gone, or its
/// server down for a moment, so a key that was kept earlier may be used instead.
struct APKeyUnavailableError: Error, CustomStringConvertible {
  let description: String
  
  /// What the server answered with, if it did.
  var status: HTTPResponseStatus?
}

/// A public key, and the actor it was verified to belong to.
struct APSignerKey {
  let actorID: String
  let publicKeyPem: String
  
  /// The actor's own document. `nil` when only its key could be read.
  let profile: (any APPublicActor)?
  
  init(actorID: String, publicKeyPem: String, profile: (any APPublicActor)? = nil) {
    self.actorID = actorID
    self.publicKeyPem = publicKeyPem
    self.profile = profile
  }
  
  /// Takes the key from an actor's document, if it is the one `keyID` names.
  /// - Throws: 401 when the document has another key, when the key names another owner, or when the
  ///   actor is not on the key's server. Only that server can speak for the actor.
  init(profile: any APPublicActor, keyID: String) throws {
    try Self.check(profile.publicKey, of: profile.actorID, against: keyID)
    self.init(actorID: profile.actorID, publicKeyPem: profile.publicKey.publicKeyPem, profile: profile)
  }
  
  private static func check(_ key: any ActorPublicKey, of actorID: String, against keyID: String) throws {
    guard APIdentifier.areSameKey(key.id, keyID) else {
      throw APAbortError(.unauthorized, reason: "The actor \(actorID) does not have the key \(keyID).")
    }
    
    guard APIdentifier.areEqual(key.owner, actorID) else {
      throw APAbortError(.unauthorized, reason: "The key does not belong to the actor it was found on.")
    }
    
    guard APIdentifier.haveSameHost(keyID, actorID) else {
      throw APAbortError(.unauthorized, reason: "The key and its actor are on different servers.")
    }
    
    guard !key.publicKeyPem.isEmpty else {
      throw APAbortError(.unauthorized, reason: "The public key of \(actorID) is empty.")
    }
  }
}

// MARK: - Fetching
extension APSignerKey {
  /// The media types an actor's document may have. Some servers only know one of the two.
  private static let accept = "application/activity+json, \(JSON_LD_HEADER)"
  
  /// What a key's URL may lead to: the actor itself, a key on its own, or a short form of the actor
  /// with little more than its key.
  private struct Document: Decodable {
    let id: String?
    
    /// The owner of a key on its own. `nil` for an actor.
    let owner: String?
    
    /// The key inside an actor's document.
    let key: APMastodonProfile.PublicKey?
    
    private enum CodingKeys: String, CodingKey {
      case id, owner, controller, publicKeyPem, publicKey
    }
    
    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      id = try values.json(.id)?.text
      key = values.first(APMastodonProfile.PublicKey.self, .publicKey)
      owner = try values.json(.publicKeyPem)?.text == nil
        ? nil
        : values.json(.owner)?.link ?? values.json(.controller)?.link
    }
  }
  
  /// The URL to fetch for `keyID`: the key id without its fragment.
  static func documentURL(of keyID: String) -> String {
    String(keyID.prefix { $0 != "#" })
  }
  
  /// Fetches the key that `keyID` names, from the server it names.
  ///
  /// An actor's document counts only when it comes from the actor's own `id`. Any other file on that
  /// server could claim to be the actor (somebody's upload, for one), so a document found elsewhere
  /// only says where to look. That makes two documents at most.
  /// - Throws: ``APKeyUnavailableError`` when a document could not be fetched, and `APAbortError`
  ///   when it was fetched but is no proof.
  static func fetch(_ keyID: String, using request: APNetworkingRequest) async throws -> APSignerKey {
    let keyURL = documentURL(of: keyID)
    let (data, source) = try await get(keyURL, using: request)
    
    guard (try? APJSONValue.checkDepth(of: data.readableBytesView)) != nil,
          let document = try? JSONDecoder().decode(Document.self, from: data) else {
      throw APAbortError(.unauthorized, reason: "There is no key at \(keyURL).")
    }
    
    if let owner = document.owner {
      guard APIdentifier.haveSameHost(keyURL, owner) else {
        throw APAbortError(.unauthorized, reason: "The key and its actor are on different servers.")
      }
      
      return try APSignerKey(profile: try await actor(at: owner, using: request), keyID: keyID)
    }
    
    guard let actorID = document.id, let key = document.key else {
      throw APAbortError(.unauthorized, reason: "There is no key at \(keyURL).")
    }
    
    if APIdentifier.areEqual(actorID, source) {
      return try APSignerKey(profile: actor(from: data, at: source), keyID: keyID)
    }
    
    try check(key, of: actorID, against: keyID)
    
    do {
      return try APSignerKey(profile: try await actor(at: actorID, using: request), keyID: keyID)
    }
    catch let error as APKeyUnavailableError {
      // GoToSocial gives its actors only to servers that sign their GET requests, and serves the
      // key to everyone, one level below the actor. Only a refusal says that this is what happened:
      // when there is no actor, the document may be anyone's file in a folder.
      guard error.status == .unauthorized || error.status == .forbidden,
            isDirectlyBelow(actorID, source) else {
        throw error
      }
      
      return APSignerKey(actorID: actorID, publicKeyPem: key.publicKeyPem)
    }
  }
  
  /// Whether `url` is `parent` with one plain path segment added, like `/users/maya/main-key`.
  static func isDirectlyBelow(_ parent: String, _ url: String) -> Bool {
    guard let parent = APIdentifier.normalized(parent),
          let url = APIdentifier.normalized(url),
          url.hasPrefix("\(parent)/") else {
      return false
    }
    
    let segment = url.dropFirst(parent.count + 1)
    
    return !segment.isEmpty && segment.utf8.allSatisfy { byte in
      switch byte {
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
           UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
        return true
      default:
        return false
      }
    }
  }
  
  /// Fetches the actor whose `id` is `url`, or the URL that `url` redirects to on the same server.
  static func actor(at url: String, using request: APNetworkingRequest, decoder: JSONDecoder = JSONDecoder()) async throws -> any APPublicActor {
    let (data, source) = try await get(url, using: request)
    return try actor(from: data, at: source, decoder: decoder)
  }
  
  /// Fetches the actor that `url` leads to: the one with that `id`, or the one whose page it is.
  ///
  /// As with a key, a document that is not at its actor's own `id` only says where to look, so this
  /// reads two documents at most, from one server.
  static func actor(leadingFrom url: String, using request: APNetworkingRequest) async throws -> any APPublicActor {
    let (data, source) = try await get(url, using: request)
    
    guard let profile = try? decodeActorProfile(from: data, using: JSONDecoder()),
          APIdentifier.haveSameHost(profile.actorID, source) else {
      throw APAbortError(.unauthorized, reason: "There is no usable actor at \(url).")
    }
    
    if APIdentifier.areEqual(profile.actorID, source) {
      return profile
    }
    
    return try await actor(at: profile.actorID, using: request)
  }
  
  private static func actor(from data: ByteBuffer, at url: String, decoder: JSONDecoder = JSONDecoder()) throws -> any APPublicActor {
    guard let profile = try? decodeActorProfile(from: data, using: decoder),
          APIdentifier.areEqual(profile.actorID, url) else {
      throw APAbortError(.unauthorized, reason: "There is no usable actor at \(url).")
    }
    
    return profile
  }
  
  /// Fetches a document from the server that `url` names, and no other.
  /// - Returns: the document, and the URL it came from after any redirects.
  private static func get(_ url: String, using request: APNetworkingRequest) async throws -> (ByteBuffer, source: String) {
    let url = try APOutboundURLGuard.validate(url, allowInsecure: request.allowsInsecureRequests)
    let response: APNetworkingResponse
    let body: ByteBuffer?
    let source: URL
    
    do {
      (response, body, source) = try await request.getFromHost(of: url, headers: ["Accept": accept])
    }
    catch let error as APAbortError {
      // A redirect was refused
      throw error
    }
    catch {
      throw APKeyUnavailableError(description: "\(url) could not be fetched: \(error)")
    }
    
    guard (200..<300).contains(response.status.code), let body else {
      throw APKeyUnavailableError(description: "\(url) answered with \(response.status.code)", status: response.status)
    }
    
    guard APIdentifier.haveSameHost(url.absoluteString, source.absoluteString) else {
      throw APAbortError(.unauthorized, reason: "\(url) leads to another server.")
    }
    
    return (body, source.absoluteString)
  }
}
