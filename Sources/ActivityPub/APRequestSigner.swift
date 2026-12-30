//
//  APRequestSigner.swift
//  ActivityPub
//
//  Signs the requests that deliver an activity to another server.
//  Created 2026-12-30.
//

import Crypto
import Foundation
import NIOHTTP1
import _CryptoExtras

/// Signs deliveries with one actor's key.
///
/// It signs the bytes you give it. Encode an activity once, sign those bytes and send the same ones:
/// a second encoding may differ, and its `Digest` with it.
///
/// ```swift
/// let signer = try APRequestSigner(keyID: "\(actor.id)#main-key", privateKeyPem: actor.privateKey)
/// let body = try encoder.encode(activity)
/// let headers = try signer.headers(forPosting: body, to: inbox)
/// ```
public struct APRequestSigner: Sendable {
  /// The URL the receiver finds the public key at.
  public let keyID: String

  private let privateKey: _RSA.Signing.PrivateKey

  /// - Parameters:
  ///   - keyID: the `id` of the key in the actor's document.
  ///   - privateKeyPem: the actor's private RSA key.
  /// - Throws: when the key cannot be read.
  public init(keyID: String, privateKeyPem: String) throws {
    self.keyID = keyID
    self.privateKey = try _RSA.Signing.PrivateKey(pemRepresentation: privateKeyPem)
  }

  /// The headers of a `POST` of `body` to `url`: `Host`, `Date`, `Digest`, `Content-Type`, and a
  /// `Signature` that covers the path with its query, the host, the date and the digest.
  /// - Parameters:
  ///   - body: the exact bytes that will be sent.
  ///   - url: where they go. Its path is signed as it is written, percent-encoding included, because
  ///     that is what is on the request line.
  ///   - date: when the request is made. Receivers refuse one that is hours old.
  public func headers(forPosting body: Data, to url: URL, at date: Date = .now) throws -> HTTPHeaders {
    let host = Self.hostHeader(for: url)
    let date = APAuthenticator.rfc2616Formatter.string(from: date)
    let digest = Self.digest(of: body)
    let signed = "(request-target): post \(Self.target(of: url))\nhost: \(host)\ndate: \(date)\ndigest: \(digest)"

    // PKCS#1 v1.5 is what `rsa-sha256` means, and what other servers check signatures with.
    let signature = try privateKey.signature(for: Data(signed.utf8), padding: .insecurePKCS1v1_5)

    return [
      "Host": host,
      "Date": date,
      "Digest": digest,
      "Content-Type": ACTIVITY_JSON_HEADER,
      "Signature": #"keyId="\#(keyID)",headers="(request-target) host date digest",signature="\#(signature.rawRepresentation.base64EncodedString())""#
    ]
  }

  /// The `Digest` header of a body.
  public static func digest(of body: Data) -> String {
    "SHA-256=\(Data(SHA256.hash(data: body)).base64EncodedString())"
  }

  /// The `Host` of a request to `url`: with the port, unless it is the usual one of its scheme.
  public static func hostHeader(for url: URL) -> String {
    let host = url.host()?.lowercased() ?? ""
    let usual = url.scheme?.lowercased() == "http" ? 80 : 443

    return url.port.flatMap { $0 == usual ? nil : "\(host):\($0)" } ?? host
  }

  /// What the request line names: the path and the query, as they are written in `url`.
  static func target(of url: URL) -> String {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
      return "/"
    }

    let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
    return path + (components.percentEncodedQuery.map { "?\($0)" } ?? "")
  }
}
