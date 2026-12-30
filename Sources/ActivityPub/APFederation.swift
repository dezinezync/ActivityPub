//
//  APFederation.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 30/10/24.
//

import Foundation
import NIOCore
import NIOHTTP1

/// **APFederationHost** manages notifying remote ActivityPub servers of new updates from your system.
///
/// This is a sparse implementation of the S2S (server-to-server) spec of ActivityPub.
///
/// In your implementation, you'll only ever need to invoke the ``federate(object:to:actorKeyId:actorPrivateKey:_:)`` method, however, the ``notify(remote:headers:body:request:)`` method is also an open implementation should you need to tweak or override it. For most cases, this can be used as-is with no changes.
///
/// To do the sending yourself, with retries for one, use ``APRequestSigner``, which signs for this class too.
open class APFederationHost {
  public static let encoder: JSONEncoder = {
    var encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.keyEncodingStrategy = .useDefaultKeys
    encoder.dataEncodingStrategy = .deferredToData
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }()
  
  public init() {
    
  }
  
  /// Federates the provided object to remote ActivityPub compliant servers.
  ///
  /// The object is encoded once. The digest that is signed and the body that is sent come from the
  /// same bytes. Errors of a remote are logged and no retries are implemented.
  /// - Parameters:
  ///   - object: the object to notify, the `ActivityObject` is encapsulated by the `APActivityResponse` for semantic purposes by the spec.
  ///   - remotes: list of remotes to notify, duplicates will be notified
  ///   - actorKeyId: the actor's key ID
  ///   - actorPrivateKey: the actor's private key
  ///   - req: networking request object which can provide a client for making the outgoing requests
  /// - Throws: when the object cannot be encoded, or the key cannot be read.
  open func federate(object: any APActivityResponse, to remotes: [URL], actorKeyId: String, actorPrivateKey: String, _ req: APNetworkingRequest) async throws {
    let body = try Self.encoder.encode(object)
    let signer = try APRequestSigner(keyID: actorKeyId, privateKeyPem: actorPrivateKey)
    
    for remote in remotes {
      guard APOutboundURLGuard.allows(remote, allowInsecure: req.allowsInsecureRequests) else {
        req.logger.warning("Refused to notify \(remote), it is not a public https URL")
        continue
      }
      
      guard !remote.path.isEmpty else {
        req.logger.warning("Refused to notify \(remote), it has no path")
        continue
      }
      
      try await notify(remote: remote, headers: try signer.headers(forPosting: body, to: remote), body: body, request: req)
    }
  }
  
  /// Notify the provided remote with the resulting content.
  ///
  /// - Warning:
  /// You may rarely need to call this method directly.
  /// Please see ``federate(object:to:actorKeyId:actorPrivateKey:_:)`` instead, which invokes this method with the correct parameter values.
  ///
  /// - Parameters:
  ///   - remote: the remote to notify, generally a `/inbox` url
  ///   - headers: the headers of the request, with its signature. See ``APRequestSigner``
  ///   - body: the content to notify, exactly as it was signed
  ///   - request: networking request object which can provide a client for making the outgoing requests
  open func notify(remote: URL, headers: HTTPHeaders, body: Data, request: APNetworkingRequest) async throws {
    if remote.absoluteString == "https://www.w3.org/ns/activitystreams#Public" {
      return
    }
    
    guard APOutboundURLGuard.allows(remote, allowInsecure: request.allowsInsecureRequests) else {
      request.logger.warning("Refused to notify \(remote), it is not a public https URL")
      return
    }
    
    do {
      let (response, _) = try await request.post(remote.absoluteString, headers: headers, data: body)
      
      // Any of them: some servers answer with 200 or 201
      guard (200...299).contains(response.status.code) else {
        request.logger.warning("\(remote) did not take the activity: \(response.status)")
        return
      }
      
      request.logger.info("Notified \(remote): \(response.status)")
    }
    catch {
      // @TODO: Observe Error
      // Errors like host unavailable, timeout, SSL errors should be queued for retrying
      request.logger.error("Could not notify \(remote): \(error)")
    }
  }
}
