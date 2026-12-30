//
//  APAuthenticator.swift
//  
//
//  Created by Nikhil Nigade on 30/08/24.
//

import Foundation
import Crypto
import _CryptoExtras

public let JSON_LD_HEADER = "application/ld+json; profile=\"https://www.w3.org/ns/activitystreams\""
public let ACTIVITY_JSON_HEADER = "application/activity+json; charset=utf-8"

/// Authenticates `Signature` header for ActivityPub requests.
///
/// When using Vapor, conformance to `AsyncRequestAuthenticator` must be added by the implementation.
public struct APAuthenticator {
  public static let rfc2616Formatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")     // POSIX locale to ensure consistency
    formatter.timeZone = TimeZone(secondsFromGMT: 0)         // GMT timezone
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'" // RFC 2616 format
    return formatter
  }()
  
  /// How old a request's `Date` may be: twelve hours.
  static let maximumAge: TimeInterval = 12 * 3600
  
  /// How far ahead of this server's clock a request's `Date` may be: one hour.
  static let maximumClockSkew: TimeInterval = 3600
  
  public init() {
    
  }
  
  /// Looks up the public key kept for an actor, as PEM, or `nil` when none is kept.
  public typealias StoredKeyLookup = (_ actorID: String) async throws -> String?
  
  /// Verifies the request's signature and says who signed it.
  ///
  /// The signature has to cover `(request-target)`, `host` and `date`, and, for a request with a
  /// body, a `Digest` header that matches the body.
  ///
  /// The key comes from the URL in the signature's `keyId`, and has to belong to the actor whose
  /// document it is in. A key from the cache that does not verify the signature is fetched again
  /// once, since the actor may have a new one. When its document cannot be fetched, because the
  /// actor or its server is gone, `storedKey` is asked for the one kept for the activity's actor.
  /// That goes for `Delete` and `Undo` only: a gone actor can take back what it did, and no more.
  ///
  /// A valid signature only proves who *sent* the request. Compare the returned signer with the
  /// `actor` of the activity in the body before acting on it.
  /// - Parameters:
  ///   - request: the incoming request, with its body collected.
  ///   - cacheProvider: cache provider for the signer's profile.
  ///   - storedKey: finds the key kept for an actor this server already knows.
  /// - Returns: the actor whose key verified the signature.
  @discardableResult
  public func authenticating(request: APNetworkingRequest, cacheProvider: APCacheProvider?, storedKey: StoredKeyLookup? = nil) async throws -> APVerifiedSigner {
    guard let signatureHeader = request.headers.first(name: "Signature") else {
      throw APAbortError(.unauthorized, reason: "Signature header missing, required for authenticated requests.")
    }
    
    try Self.verifyDate(of: request)
    
    let signature = try APSignatureHeader(signatureHeader)
    let hasBody = request.method == .POST || request.bodyData?.isEmpty == false
    
    var requiredHeaders = ["(request-target)", "host", "date"]
    
    if hasBody {
      requiredHeaders.append("digest")
    }
    
    // Whatever the signature leaves out can be changed without breaking it.
    guard requiredHeaders.allSatisfy(signature.headers.contains) else {
      throw APAbortError(.unauthorized, reason: "The signature must cover: \(requiredHeaders.joined(separator: " ")).")
    }
    
    if hasBody {
      try Self.verifyDigest(of: request)
    }
    
    let signedData = try prepareSignedData(from: request, headersList: signature.headers)
    
    guard let signatureData = Data(base64Encoded: signature.signature) else {
      throw Self.mismatch
    }
    
    let cacheKey = APSignerKey.documentURL(of: signature.keyID)
    
    // A cached profile is held to everything a fetched one is. One that fails is fetched again.
    if let profile = try? await cacheProvider?.getCachedActorProfile(for: cacheKey),
       let key = try? APSignerKey(profile: profile, keyID: signature.keyID),
       verifySignature(publicKeyPem: key.publicKeyPem, signatureData: signatureData, signedData: signedData) {
      return APVerifiedSigner(key, cacheKey: cacheKey)
    }
    
    let key: APSignerKey
    var usedStoredKey = false
    
    do {
      key = try await APSignerKey.fetch(signature.keyID, using: request)
      
      if let profile = key.profile {
        try? await cacheProvider?.cacheActorProfile(profile: profile, uri: cacheKey)
      }
    }
    catch let error as APKeyUnavailableError {
      request.logger.info("No key for \(signature.keyID): \(error)")
      
      // A key that is not at the actor's own URL does not say whose it is, but the activity does.
      let activity = try? APActivityEnvelope(body: request.bodyData)
      
      guard activity?.type == "Delete" || activity?.type == "Undo",
            let actorID = activity?.actor,
            APIdentifier.haveSameHost(signature.keyID, actorID),
            let storedKey = try await storedKey?(actorID) else {
        throw APAbortError(.unauthorized, reason: "The key \(signature.keyID) could not be fetched.")
      }
      
      key = APSignerKey(actorID: actorID, publicKeyPem: storedKey)
      usedStoredKey = true
    }
    
    guard verifySignature(publicKeyPem: key.publicKeyPem, signatureData: signatureData, signedData: signedData) else {
      throw Self.mismatch
    }
    
    request.logger.info("Validated signature for \(key.actorID)")
    
    return APVerifiedSigner(key, cacheKey: cacheKey, usedStoredKey: usedStoredKey)
  }
  
  private static let mismatch = APAbortError(.unauthorized, reason: "Signature mismatch, please verify the signature provided in the headers.")
  
  /// Checks that the request was made recently.
  static func verifyDate(of request: APNetworkingRequest, now: Date = Date()) throws {
    guard let dateStr = request.headers.first(name: "Date") else {
      throw APAbortError(.badRequest, reason: "Date header not included in the request")
    }
    
    guard let date = Self.rfc2616Formatter.date(from: dateStr) else {
      throw APAbortError(.badRequest, reason: "Date value in the header must be RFC2616 formatted")
    }
    
    let age = now.timeIntervalSince(date)
    
    guard age <= Self.maximumAge else {
      throw APAbortError(.badRequest, reason: "Stale request")
    }
    
    guard age >= -Self.maximumClockSkew else {
      throw APAbortError(.badRequest, reason: "The request is dated in the future")
    }
  }
  
  /// Checks the `Digest` header (`SHA-256=<base64>`) against the body.
  static func verifyDigest(of request: APNetworkingRequest) throws {
    guard let header = request.headers.first(name: "Digest") else {
      throw APAbortError(.unauthorized, reason: "Digest header missing, required for requests with a body.")
    }
    
    // The header may list the same body under several algorithms, separated by commas.
    var digest: Data?
    
    for entry in header.split(separator: ",") where digest == nil {
      let pair = entry.split(separator: "=", maxSplits: 1)
      
      guard pair.count == 2,
            pair[0].trimmingCharacters(in: .whitespaces).uppercased() == "SHA-256" else {
        continue
      }
      
      digest = Data(base64Encoded: pair[1].trimmingCharacters(in: .whitespaces))
    }
    
    guard let expected = digest else {
      throw APAbortError(.unauthorized, reason: "The Digest header must have the form SHA-256=<base64>.")
    }
    
    guard Data(SHA256.hash(data: request.bodyData ?? Data())) == expected else {
      throw APAbortError(.unauthorized, reason: "The Digest header does not match the request's body.")
    }
  }
  
  /// Prepares the data for signing based on the headers list included in the `Signature` header of the request.
  /// - Parameters:
  ///   - request: the request (header values are fetched from this instance)
  ///   - headersList: the list of headers included in the `Signature` header
  /// - Returns: the `.utf8` Data representation of the assumed signed string
  /// - Throws: 401 when a header the signature lists is not in the request.
  fileprivate func prepareSignedData(from request: APNetworkingRequest, headersList: [String]) throws -> Data {
    let signingStrings: [String] = try headersList.map { header in
      if header == "(request-target)" {
        return "\(header): \(request.method.rawValue.lowercased()) \(Self.target(of: request))"
      }
      
      if let headerValue = request.headers.first(name: header) {
        return "\(header): \(headerValue)"
      }
      
      throw APAbortError(.unauthorized, reason: "The signature covers \(header), which is not in the request.")
    }
    
    let signingString = signingStrings.joined(separator: "\n")

    return Data(signingString.utf8)
  }
  
  /// What the request line named: the path and the query as they arrived, which is what the sender
  /// signed. A decoded path is another string when there is a space or an accent in it.
  private static func target(of request: APNetworkingRequest) -> String {
    let target = request.uri.description
    
    // An adopter may keep the whole URL. Only its path and query were on the request line.
    guard !target.hasPrefix("/"), let url = URL(string: target) else {
      return target
    }
    
    return APRequestSigner.target(of: url)
  }
  
  /// Verify the RSA signature included in the headers
  /// - Parameters:
  ///   - publicKeyPem: the actor's public key
  ///   - signatureData: the signature component (RSA-256 encrypted) provided in the header
  ///   - signedData: the signed data we generate based on the headers list and digest
  /// - Returns: `true` if the signature is valid, `false` if it is not or the key cannot be read.
  fileprivate func verifySignature(publicKeyPem: String, signatureData: Data, signedData: Data) -> Bool {
    guard let publicKey = try? _RSA.Signing.PublicKey(pemRepresentation: publicKeyPem) else {
      return false
    }
    
    let sigKey = _RSA.Signing.RSASignature(rawRepresentation: signatureData)
    
    // `rsa-sha256`, which every server we know of signs with, is PKCS#1 v1.5. The name in Swift Crypto
    // is a warning against choosing it for something new. It is the protocol's choice, not ours.
    if publicKey.isValidSignature(sigKey, for: signedData, padding: .insecurePKCS1v1_5) {
      return true
    }
    
    // PSS, the default of Swift Crypto. A server has to choose it on purpose, but it is no weaker.
    return publicKey.isValidSignature(sigKey, for: signedData, padding: .PSS)
  }
}

// MARK: - APVerifiedSigner
/// The actor whose key verified a request's signature.
public struct APVerifiedSigner: Sendable {
  /// The actor's `id`, as its profile gives it.
  public let actorID: String
  
  /// The key that verified the signature.
  public let publicKeyPem: String
  
  /// The actor's document, from its own server or the cache.
  ///
  /// `nil` when only the key could be had: from the key that was kept for an actor that is gone, or
  /// from a server that gives its actors only to signed requests.
  public let profile: (any APPublicActor)?
  
  /// The URI the profile is cached under. It is not the `actorID` when the key has a URL of its own.
  public let cacheKey: String
  
  /// Whether the key was the one kept by this server, since the actor could not be reached. This
  /// signer may take things back, but do not store it again.
  public let usedStoredKey: Bool
  
  /// - Parameter cacheKey: the URI the profile is cached under, by default the `actorID`.
  public init(actorID: String, publicKeyPem: String, profile: (any APPublicActor)? = nil, cacheKey: String? = nil, usedStoredKey: Bool = false) {
    self.actorID = actorID
    self.publicKeyPem = publicKeyPem
    self.profile = profile
    self.cacheKey = cacheKey ?? actorID
    self.usedStoredKey = usedStoredKey
  }
  
  init(_ key: APSignerKey, cacheKey: String, usedStoredKey: Bool = false) {
    self.init(actorID: key.actorID, publicKeyPem: key.publicKeyPem, profile: key.profile, cacheKey: cacheKey, usedStoredKey: usedStoredKey)
  }
  
  /// Whether `actor` (the `actor` of an activity) is this signer.
  public func isActor(_ actor: URL) -> Bool {
    isActor(actor.absoluteString)
  }
  
  /// Whether `actor`, an actor's `id`, is this signer.
  public func isActor(_ actor: String) -> Bool {
    APIdentifier.areEqual(actor, actorID)
  }
}

// MARK: - APSignatureHeader
/// The parts of a `Signature` header that verifying it needs.
///
/// The header is a comma-separated list of `name="value"` pairs, in any order. Pairs this
/// implementation has no use for (`algorithm`, `created`) are ignored.
struct APSignatureHeader: Equatable {
  let keyID: String
  
  /// The names of the signed headers, in lower case and in the order they were signed.
  let headers: [String]
  
  let signature: String
  
  init(_ header: String) throws {
    var values: [String: String] = [:]
    var rest = Substring(header)
    
    while true {
      rest = rest.drop { $0 == "," || $0.isWhitespace }
      
      guard !rest.isEmpty else {
        break
      }
      
      guard let equals = rest.firstIndex(of: "=") else {
        throw Self.malformed
      }
      
      let name = rest[..<equals].trimmingCharacters(in: .whitespaces)
      rest = rest[rest.index(after: equals)...]
      
      let value: Substring
      
      if rest.first == "\"" {
        rest.removeFirst()
        
        guard let quote = rest.firstIndex(of: "\"") else {
          throw Self.malformed
        }
        
        value = rest[..<quote]
        rest = rest[rest.index(after: quote)...]
      }
      else {
        value = rest.prefix { $0 != "," }
        rest = rest[value.endIndex...]
      }
      
      // A repeated name could be read one way here and another way elsewhere.
      guard values.updateValue(String(value), forKey: name) == nil else {
        throw Self.malformed
      }
    }
    
    guard let keyID = values["keyId"], !keyID.isEmpty,
          let headers = values["headers"],
          let signature = values["signature"], !signature.isEmpty else {
      throw APAbortError(.unauthorized, reason: "Incomplete Signature header components.")
    }
    
    self.keyID = keyID
    self.headers = headers
      .split { $0 == " " || $0 == "," }
      .map { $0.lowercased() }
    self.signature = signature
  }
  
  private static let malformed = APAbortError(.unauthorized, reason: "Invalid signature format.")
}
