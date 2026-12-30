//
//  APAuthenticatorTests.swift
//  ActivityPub
//
//  Verifying a request's signature, its digest and its date, and who the signer is.
//  Created 30/12/26.
//

import XCTest
import Logging
import NIOConcurrencyHelpers
import NIOCore
import NIOHTTP1
import Vapor
import _CryptoExtras
@testable import ActivityPub

// MARK: - Stubs
private struct StubResponse: APNetworkingResponse {
  let status: HTTPResponseStatus
  var headers: HTTPHeaders = [:]
  let contentType: HTTPMediaType = .json
}

/// An incoming request whose outgoing requests are answered from `documents`, by URL.
private struct StubRequest: APNetworkingRequest {
  var method: HTTPMethod = .POST
  var uri: CustomStringConvertible = "/ap/inbox"
  var headers: HTTPHeaders = [:]
  var bodyData: Data?
  var documents: [String: String] = [:]
  /// What a URL without a document is answered with, if not 404.
  var statuses: [String: HTTPResponseStatus] = [:]
  
  /// Where a URL leads, for `getFromHost(of:headers:)` only.
  var redirects: [String: String] = [:]
  
  let fetched = NIOLockedValueBox<[String]>([])
  let logger = Logger(label: "test")
  let contentType: HTTPMediaType? = nil

  var resourceURL: URL? {
    URL(string: uri.description)
  }

  func get(_ url: CustomStringConvertible, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?) {
    fetched.withLockedValue { $0.append(url.description) }
    
    guard let document = documents[url.description] else {
      return (StubResponse(status: statuses[url.description] ?? .notFound), nil)
    }

    return (StubResponse(status: .ok), ByteBuffer(string: document))
  }

  func getFromHost(of url: URL, headers: HTTPHeaders) async throws -> (APNetworkingResponse, ByteBuffer?, URL) {
    let source = redirects[url.absoluteString].flatMap { URL(string: $0) } ?? url
    let (response, body) = try await get(source, headers: headers)
    return (response, body, source)
  }

  func post<C>(_ url: CustomStringConvertible, headers: HTTPHeaders, body: C, contentType: HTTPMediaType) async throws -> (APNetworkingResponse, ByteBuffer?) where C: APContent {
    XCTFail("Nothing here should be delivered")
    return (StubResponse(status: .internalServerError), nil)
  }

  func post(_ url: CustomStringConvertible, headers: HTTPHeaders, data: Data) async throws -> (APNetworkingResponse, ByteBuffer?) {
    XCTFail("Nothing here should be delivered")
    return (StubResponse(status: .internalServerError), nil)
  }

  func encode<C: Content>(_ content: C, as contentType: HTTPMediaType) throws { }
}

/// Holds one profile, whatever it is asked for, until another is stored.
private struct StubCache: APCacheProvider {
  let stored: NIOLockedValueBox<(any APPublicActor)?>

  init(profile: (any APPublicActor)? = nil) {
    stored = NIOLockedValueBox(profile)
  }

  func getCachedActorProfile(for uri: String) async throws -> (any APPublicActor)? {
    stored.withLockedValue { $0 }
  }

  func cacheActorProfile(profile: any APPublicActor, uri: String) async throws {
    stored.withLockedValue { $0 = profile }
  }
}

// MARK: - Tests
final class APAuthenticatorTests: XCTestCase {
  private static let actor = "https://remote.example/users/maya"
  private static let keyResult = Result { try _RSA.Signing.PrivateKey(keySize: .bits2048) }

  private func key() throws -> _RSA.Signing.PrivateKey {
    try Self.keyResult.get()
  }

  private func profile(id: String = actor, owner: String? = nil, keyID: String? = nil, pem: String? = nil, inbox: Bool = true) throws -> String {
    var object: [String: Any] = [
      "id": id, "type": "Person", "preferredUsername": "maya",
      "publicKey": [
        "id": keyID ?? "\(id)#main-key", "owner": owner ?? id,
        "publicKeyPem": try pem ?? key().publicKey.pemRepresentation
      ]
    ]

    if inbox {
      object["inbox"] = "\(id)/inbox"
    }

    return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }

  private func decoded(_ document: String) throws -> APMastodonProfile {
    try JSONDecoder().decode(APMastodonProfile.self, from: Data(document.utf8))
  }

  /// The one document that a `keyId` with a fragment leads to.
  private func documents(profile: String) -> [String: String] {
    [Self.actor: profile]
  }

  private func signedRequest(
    keyID: String = "\(actor)#main-key",
    body: String = #"{"type":"Like"}"#,
    signing names: [String] = ["(request-target)", "host", "date", "digest"],
    date: Date = Date(),
    digest: String? = nil,
    documents: [String: String]
  ) throws -> StubRequest {
    var request = StubRequest(bodyData: Data(body.utf8), documents: documents)
    let sha = Data(SHA256.hash(data: Data(body.utf8))).base64EncodedString()

    request.headers.add(name: "Host", value: "incise.app")
    request.headers.add(name: "Date", value: APAuthenticator.rfc2616Formatter.string(from: date))
    request.headers.add(name: "Digest", value: digest ?? "SHA-256=\(sha)")

    let signed = names.map { name in
      name == "(request-target)" ? "\(name): post /ap/inbox" : "\(name): \(request.headers.first(name: name) ?? "")"
    }.joined(separator: "\n")
    let signature = try key().signature(for: Data(signed.utf8), padding: .insecurePKCS1v1_5)

    request.headers.add(
      name: "Signature",
      value: #"keyId="\#(keyID)",algorithm="rsa-sha256",headers="\#(names.joined(separator: " "))",signature="\#(signature.rawRepresentation.base64EncodedString())""#
    )

    return request
  }

  private func assertRefused(
    _ request: StubRequest,
    with status: HTTPResponseStatus = .unauthorized,
    cache: StubCache? = nil,
    storedKey: APAuthenticator.StoredKeyLookup? = nil,
    line: UInt = #line
  ) async {
    do {
      let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: cache, storedKey: storedKey)
      XCTFail("Accepted as \(signer.actorID)", line: line)
    }
    catch {
      XCTAssertEqual((error as? APAbortError)?.status, status, "\(error)", line: line)
    }
  }

  func testAValidSignatureNamesItsSigner() async throws {
    let request = try signedRequest(documents: documents(profile: try profile()))
    let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)

    XCTAssertEqual(signer.actorID, Self.actor)
    XCTAssertTrue(signer.isActor(try XCTUnwrap(URL(string: "https://REMOTE.example/users/maya/"))))
    XCTAssertFalse(signer.isActor(try XCTUnwrap(URL(string: "https://remote.example/users/other"))))
  }

  func testWhatTheSignerSignsIsVerified() async throws {
    let signer = try APRequestSigner(keyID: "\(Self.actor)#main-key", privateKeyPem: try key().pemRepresentation)
    let body = Data(#"{"type":"Follow"}"#.utf8)
    let targets = [
      "/inbox", "/ap/the%20potters/inbox.json", "/ap/p%C3%B6tters/inbox.json", "/a%2Fb/inbox", "/inbox?x=1", "/inbox?for=the%20potters&x=%26"
    ]

    for target in targets {
      let url = try XCTUnwrap(URL(string: "https://incise.app\(target)"))
      var request = StubRequest(headers: try signer.headers(forPosting: body, to: url), bodyData: body, documents: documents(profile: try profile()))

      // As Vapor has it, as text, and as a whole URL
      for uri in [URI(path: target), target, url.absoluteString] as [any CustomStringConvertible] {
        request.uri = uri
        let verified = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)
        XCTAssertEqual(verified.actorID, Self.actor, target)
      }

      for other in targets where other != target {
        request.uri = URI(path: other)
        await assertRefused(request)
      }
    }
  }

  func testAKeyOwnedBySomeoneElseIsRefused() async throws {
    let profile = try profile(owner: "https://remote.example/users/other")
    await assertRefused(try signedRequest(documents: documents(profile: profile)))
  }

  // MARK: Finding the key
  func testOnlyTheKeysOwnURLIsFetched() async throws {
    let request = try signedRequest(documents: documents(profile: try profile()))
    let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)

    XCTAssertEqual(request.fetched.withLockedValue { $0 }, [Self.actor])
    XCTAssertEqual((signer.profile as? APMastodonProfile)?.inbox, "\(Self.actor)/inbox")
  }

  func testAnActorAtTheRootOfItsServer() async throws {
    let root = "https://remote.example/"
    let request = try signedRequest(keyID: "\(root)#main-key", documents: [root: try profile(id: root)])
    let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)

    XCTAssertEqual(signer.actorID, root)
  }

  func testAKeyOnItsOwnLeadsToItsOwner() async throws {
    let keyID = "https://remote.example/keys/7"

    for owner in ["owner", "controller"] {
      let bare = #"{"id":"\#(keyID)","\#(owner)":"\#(Self.actor)","publicKeyPem":"unused"}"#
      let request = try signedRequest(keyID: keyID, documents: [keyID: bare, Self.actor: try profile(keyID: keyID)])
      let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)
      XCTAssertEqual(signer.actorID, Self.actor)

      // The owner has to list the key too: anyone can say a key belongs to someone.
      await assertRefused(try signedRequest(keyID: keyID, documents: [keyID: bare, Self.actor: try profile()]))
    }

    let elsewhere = #"{"id":"\#(keyID)","owner":"https://other.example/users/maya","publicKeyPem":"unused"}"#
    await assertRefused(try signedRequest(keyID: keyID, documents: [keyID: elsewhere]))
  }

  func testAKeyBelowItsActor() async throws {
    let keyID = "\(Self.actor)/main-key"
    let short = try profile(keyID: keyID, inbox: false)

    // The actor itself is read when it can be.
    let open = try signedRequest(keyID: keyID, documents: [keyID: short, Self.actor: try profile(keyID: keyID)])
    let known = try await APAuthenticator().authenticating(request: open, cacheProvider: nil)
    XCTAssertEqual(known.actorID, Self.actor)
    XCTAssertNotNil(known.profile)

    // GoToSocial refuses it to a request that is not signed. The key is enough to know the signer.
    var closed = try signedRequest(keyID: keyID, documents: [keyID: short])

    for status in [HTTPResponseStatus.unauthorized, .forbidden] {
      closed.statuses = [Self.actor: status]
      let signer = try await APAuthenticator().authenticating(request: closed, cacheProvider: nil)
      XCTAssertEqual(signer.actorID, Self.actor)
      XCTAssertEqual(signer.cacheKey, keyID)
      XCTAssertNil(signer.profile)
    }

    // Without a refusal the actor may not exist, and the document may be anyone's file in a folder.
    for status in [HTTPResponseStatus.notFound, .gone, .internalServerError] {
      closed.statuses = [Self.actor: status]
      await assertRefused(closed)
    }
  }

  func testAFileOnTheSameServerCannotSpeakForAnActor() async throws {
    // An upload that says it is Maya, with the uploader's key.
    for upload in ["https://remote.example/media/maya.json", "\(Self.actor)/../../media/maya", "\(Self.actor)/a/b"] {
      var request = try signedRequest(keyID: upload, documents: [upload: try profile(keyID: upload)])
      request.statuses = [Self.actor: .unauthorized]
      await assertRefused(request)
    }
  }

  func testADocumentIsHeldToTheURLItCameFrom() async throws {
    let page = "https://remote.example/@maya"
    let keyID = "\(page)#main-key"

    // The page leads to the actor, on the same server.
    var moved = try signedRequest(keyID: keyID, documents: [Self.actor: try profile(keyID: keyID)])
    moved.redirects = [page: Self.actor]
    let signer = try await APAuthenticator().authenticating(request: moved, cacheProvider: nil)
    XCTAssertEqual(signer.actorID, Self.actor)
    XCTAssertEqual(moved.fetched.withLockedValue { $0 }, [Self.actor])

    // The actor's own URL leads to a file, whose claim to be the actor then counts for nothing.
    for file in ["https://remote.example/media/maya.json", "https://evil.example/users/maya"] {
      var request = try signedRequest(documents: [file: try profile()])
      request.redirects = [Self.actor: file]
      await assertRefused(request)
    }
  }

  func testAProfileCannotClaimAnotherServersActor() async throws {
    // evil.example serves a profile that says it is remote.example's Maya, with evil's own key.
    let url = "https://evil.example/maya.json"

    for keyID in [nil, "\(url)#main-key"] {
      let request = try signedRequest(keyID: "\(url)#main-key", documents: [url: try profile(keyID: keyID)])
      await assertRefused(request)
    }
  }

  func testAnotherKeyOfTheActorIsRefused() async throws {
    await assertRefused(try signedRequest(keyID: "\(Self.actor)#other-key", documents: documents(profile: try profile())))
  }

  func testACachedProfileIsHeldToItsServer() async throws {
    let request = try signedRequest(keyID: "https://evil.example/users/maya#main-key", documents: [:])
    await assertRefused(request, cache: StubCache(profile: try decoded(try profile())))
  }

  func testACachedKeyIsUsedAndANewOneIsFetchedOnce() async throws {
    let current = try signedRequest(documents: [:])
    try await APAuthenticator().authenticating(request: current, cacheProvider: StubCache(profile: try decoded(try profile())))
    XCTAssertEqual(current.fetched.withLockedValue { $0 }, [])

    let oldPEM = try _RSA.Signing.PrivateKey(keySize: .bits2048).publicKey.pemRepresentation
    let cache = StubCache(profile: try decoded(try profile(pem: oldPEM)))
    let rotated = try signedRequest(documents: documents(profile: try profile()))
    try await APAuthenticator().authenticating(request: rotated, cacheProvider: cache)
    XCTAssertEqual(rotated.fetched.withLockedValue { $0 }, [Self.actor])
    XCTAssertEqual(cache.stored.withLockedValue { $0 as? APMastodonProfile }?.publicKey.publicKeyPem, try key().publicKey.pemRepresentation)

    let forged = try signedRequest(documents: documents(profile: try profile(pem: oldPEM)))
    await assertRefused(forged, cache: StubCache(profile: try decoded(try profile(pem: oldPEM))))
    XCTAssertEqual(forged.fetched.withLockedValue { $0 }, [Self.actor])
  }

  // MARK: Actors that are gone
  func testAStoredKeyStandsInForAGoneActor() async throws {
    let pem = try key().publicKey.pemRepresentation
    let body = #"{"type":"Delete","actor":"\#(Self.actor)","object":"\#(Self.actor)"}"#
    let lookup: APAuthenticator.StoredKeyLookup = { $0 == Self.actor ? pem : nil }

    for keyID in ["\(Self.actor)#main-key", "\(Self.actor)/main-key"] {
      let request = try signedRequest(keyID: keyID, body: body, documents: [:])
      let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil, storedKey: lookup)
      XCTAssertEqual(signer.actorID, Self.actor)
      XCTAssertNil(signer.profile)

      await assertRefused(request)
      await assertRefused(request, storedKey: { _ in nil })
      await assertRefused(request, storedKey: { _ in try _RSA.Signing.PrivateKey(keySize: .bits2048).publicKey.pemRepresentation })
    }

    // It is for taking things back, and for nothing else.
    for (type, isAccepted) in [("Undo", true), ("Like", false), ("Create", false), ("Follow", false), ("Announce", false)] {
      let body = #"{"type":"\#(type)","actor":"\#(Self.actor)","object":"\#(Self.actor)/1"}"#
      let request = try signedRequest(body: body, documents: [:])

      if isAccepted {
        let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil, storedKey: lookup)
        XCTAssertTrue(signer.usedStoredKey)
      }
      else {
        await assertRefused(request, storedKey: lookup)
      }
    }

    // The activity's actor is only a claim: a key from another server never stands in for it.
    await assertRefused(try signedRequest(keyID: "https://evil.example/u#main-key", body: body, documents: [:]), storedKey: lookup)
  }

  func testAStoredKeyIsNotAskedForWhenTheDocumentIsRefused() async throws {
    let request = try signedRequest(documents: documents(profile: try profile(owner: "https://remote.example/users/other")))

    await assertRefused(request, storedKey: { _ in
      XCTFail("The document was there")
      return nil
    })
  }

  func testAnEnvelopeReadsAnyActivity() throws {
    func envelope(_ json: String) -> APActivityEnvelope? {
      try? APActivityEnvelope(body: Data(json.utf8))
    }

    let id = Self.actor
    XCTAssertEqual(envelope(#"{"type":"Delete","actor":"\#(id)","object":"\#(id)"}"#)?.isActorDeletion, true)
    XCTAssertEqual(envelope(#"{"type":["Delete"],"actor":{"id":"\#(id)"},"object":{"id":"\#(id)","type":"Person"}}"#)?.isActorDeletion, true)
    XCTAssertEqual(envelope(#"{"type":"Delete","actor":"\#(id)","object":"\#(id)/notes/1"}"#)?.isActorDeletion, false)
    XCTAssertEqual(envelope(#"{"type":"Move","actor":"\#(id)","object":"\#(id)"}"#)?.isActorDeletion, false)
    XCTAssertEqual(envelope("{}")?.isActorDeletion, false)
    XCTAssertNil(envelope("[]"))
    XCTAssertThrowsError(try APActivityEnvelope(body: nil))

    // Something of the actor's, or another account, is not the actor.
    for object in ["\(id)#main-key", "\(id)#", "\(id)2"] {
      XCTAssertEqual(envelope(#"{"type":"Delete","actor":"\#(id)","object":"\#(object)"}"#)?.isActorDeletion, false, object)
    }
  }

  // MARK: The body, the date and the signed headers
  func testAChangedBodyIsRefused() async throws {
    var request = try signedRequest(documents: documents(profile: try profile()))
    request.bodyData = Data(#"{"type":"Delete"}"#.utf8)
    await assertRefused(request)

    request.bodyData = nil
    await assertRefused(request)
  }

  func testTheDigestHasToBeThereAndWellFormed() async throws {
    let documents = documents(profile: try profile())

    var missing = try signedRequest(documents: documents)
    missing.headers.remove(name: "Digest")
    await assertRefused(missing)

    for digest in ["", "SHA-256", "SHA-256=", "SHA-256=???", "MD5=1B2M2Y8AsgTpgAmY7PhCfg=="] {
      await assertRefused(try signedRequest(digest: digest, documents: documents))
    }
  }

  func testADigestListIsReadForSHA256() throws {
    let body = Data("hello".utf8)
    var request = StubRequest(bodyData: body)
    let sha = Data(SHA256.hash(data: body)).base64EncodedString()

    request.headers.replaceOrAdd(name: "Digest", value: "MD5=XUFAKrxLKna5cZ2REBfFkg==, sha-256=\(sha)")
    XCTAssertNoThrow(try APAuthenticator.verifyDigest(of: request))
  }

  func testEveryRequiredHeaderHasToBeSigned() async throws {
    let documents = documents(profile: try profile())
    let all = ["(request-target)", "host", "date", "digest"]

    for left in all {
      await assertRefused(try signedRequest(signing: all.filter { $0 != left }, documents: documents))
    }
  }

  func testASignedHeaderThatIsMissingIsRefused() async throws {
    var request = try signedRequest(documents: documents(profile: try profile()))
    request.headers.remove(name: "Host")
    await assertRefused(request)
  }

  func testTheDateHasToBeRecent() async throws {
    let documents = documents(profile: try profile())
    let hour: TimeInterval = 3600

    for offset in [-13 * hour, 2 * hour] {
      await assertRefused(try signedRequest(date: Date(timeIntervalSinceNow: offset), documents: documents), with: .badRequest)
    }

    for offset in [-11 * hour, 0.5 * hour] {
      let request = try signedRequest(date: Date(timeIntervalSinceNow: offset), documents: documents)
      let signer = try await APAuthenticator().authenticating(request: request, cacheProvider: nil)
      XCTAssertEqual(signer.actorID, Self.actor)
    }
  }

  func testAPrivateKeyIDIsNeverFetched() async throws {
    for keyID in ["https://127.0.0.1/users/maya", "http://remote.example/users/maya", "https://localhost/users/maya"] {
      await assertRefused(try signedRequest(keyID: keyID, documents: [:]), with: .badRequest)
    }
  }

  // MARK: Finding an account by its handle
  /// The three documents that lead from an account's page to its profile.
  private func handleDocuments(href: String = actor, before: String = "") throws -> [String: String] {
    [
      "https://remote.example/.well-known/host-meta":
        #"<XRD>\#(before)<Link rel="lrdd" template="https://remote.example/.well-known/webfinger?resource={uri}"/></XRD>"#,
      "https://remote.example/.well-known/webfinger?resource=acct:maya@remote.example":
        #"{"subject":"acct:maya@remote.example","aliases":[],"links":[{"rel":"self","type":"application/activity+json","href":"\#(href)"}]}"#,
      href: try profile(id: href)
    ]
  }

  private func handleLookup(_ url: String, documents: [String: String]) async throws -> any APPublicActor {
    try await fetchActorProfile(from: try XCTUnwrap(URL(string: url)), using: StubRequest(documents: documents), cacheProvider: nil)
  }

  func testAHandleLeadsToItsProfile() async throws {
    // Text outside the basic plane counts twice in UTF-16, and a joined emoji once as a Character.
    for before in ["", "<!-- caf\u{65}\u{301} \u{1F469}\u{200D}\u{1F3A8} \u{1F3A8} -->\r\n"] {
      let profile = try await handleLookup("https://remote.example/@maya", documents: try handleDocuments(before: before))
      XCTAssertEqual(profile.actorID, Self.actor)
    }
  }

  func testWebFingerIsAskedFirstAndHostMetaOnlyWhenThatFails() async throws {
    let page = try XCTUnwrap(URL(string: "https://remote.example/@maya"))
    let webFinger = "https://remote.example/.well-known/webfinger?resource=acct:maya@remote.example"
    let hostMeta = "https://remote.example/.well-known/host-meta"
    let elsewhere = "https://finger.remote.example/find?resource="

    // No host-meta, no `aliases`, a null property, links with little in them, and the other media type
    let direct = StubRequest(documents: [
      webFinger: #"{"subject":"acct:maya@remote.example","properties":{"https://remote.example/name":null},"links":[{"rel":"copyright"},{"href":"https://remote.example/nothing"},{"rel":"self","type":"application/ld+json; profile=\"https://www.w3.org/ns/activitystreams\"","href":"\#(Self.actor)"}]}"#,
      Self.actor: try profile()
    ])
    let found = try await fetchActorProfile(from: page, using: direct, cacheProvider: nil)
    XCTAssertEqual(found.actorID, Self.actor)
    XCTAssertEqual(direct.fetched.withLockedValue { $0 }, [webFinger, Self.actor])

    let moved = StubRequest(documents: [
      hostMeta: #"<XRD><Link rel="lrdd" template="\#(elsewhere){uri}"/></XRD>"#,
      "\(elsewhere)acct:maya@remote.example": #"{"subject":"acct:maya@remote.example","links":[{"rel":"self","type":"application/activity+json","href":"\#(Self.actor)"}]}"#,
      Self.actor: try profile()
    ])
    let movedProfile = try await fetchActorProfile(from: page, using: moved, cacheProvider: nil)
    XCTAssertEqual(movedProfile.actorID, Self.actor)
    XCTAssertEqual(moved.fetched.withLockedValue { $0 }, [webFinger, hostMeta, "\(elsewhere)acct:maya@remote.example", Self.actor])

    // Neither is there: what WebFinger said counts
    await assertLookupRefused(with: .notFound) { try await fetchActorProfile(from: page, using: StubRequest(), cacheProvider: nil) }
  }

  func testAHandleWithoutANameOrOnThePrivateNetworkIsRefused() async throws {
    let href = "https://192.168.1.1/users/maya"

    for (url, documents) in [
      ("https://remote.example", try handleDocuments()), ("https://remote.example/", try handleDocuments()),
      ("https://remote.example/@", try handleDocuments()), ("https://remote.example/@maya", try handleDocuments(href: href))
    ] {
      do {
        _ = try await handleLookup(url, documents: documents)
        XCTFail("Accepted \(url)")
      }
      catch {
        XCTAssertEqual((error as? APAbortError)?.status, .badRequest, "\(url): \(error)")
      }
    }
  }

  func testAProfileFoundByItsHandleComesFromItsOwnServer() async throws {
    let page = try XCTUnwrap(URL(string: "https://remote.example/@maya"))
    var request = StubRequest(documents: try handleDocuments(href: "https://remote.example/ap/maya"))

    // The profile's URL leads elsewhere on its server: the id is held to where the document was
    request.documents[Self.actor] = try profile()
    request.redirects = ["https://remote.example/ap/maya": Self.actor]
    let found = try await fetchActorProfile(from: page, using: request, cacheProvider: nil)
    XCTAssertEqual(found.actorID, Self.actor)

    // To another server, which then says it is the actor that was asked for
    request.documents["https://mallory.example/maya"] = try profile(id: "https://remote.example/ap/maya")
    request.redirects = ["https://remote.example/ap/maya": "https://mallory.example/maya"]
    await assertLookupRefused { try await fetchActorProfile(from: page, using: request, cacheProvider: nil) }
  }

  // MARK: Finding an account by its URL
  func testAnActorIsFetchedFromItsOwnURL() async throws {
    // Nothing in this URL is a name, and there is no WebFinger to ask
    let id = "https://remote.example/users/9abc"
    let url = try XCTUnwrap(URL(string: id))
    let page = try XCTUnwrap(URL(string: "https://remote.example/@maya"))
    let document = try profile(id: id)

    let direct = StubRequest(documents: [id: document])
    let found = try await fetchActor(at: url, using: direct, cacheProvider: nil)
    XCTAssertEqual(found.actorID, id)
    XCTAssertEqual(direct.fetched.withLockedValue { $0 }, [id])

    // The account's page has the same document, and the actor's own URL confirms it
    let paged = StubRequest(documents: [id: document, page.absoluteString: document])
    let foundByPage = try await fetchActor(at: page, using: paged, cacheProvider: nil)
    XCTAssertEqual(foundByPage.actorID, id)
    XCTAssertEqual(paged.fetched.withLockedValue { $0 }, [page.absoluteString, id])

    // A page that nothing confirms, another server's actor, a redirect to another server
    await assertLookupRefused(with: .notFound) { try await fetchActor(at: page, using: StubRequest(documents: [page.absoluteString: document]), cacheProvider: nil) }
    let foreign = StubRequest(documents: [id: try profile(id: "https://mallory.example/users/maya")])
    await assertLookupRefused { try await fetchActor(at: url, using: foreign, cacheProvider: nil) }
    var redirected = StubRequest(documents: ["https://mallory.example/maya": document])
    redirected.redirects = [id: "https://mallory.example/maya"]
    await assertLookupRefused { [redirected] in try await fetchActor(at: url, using: redirected, cacheProvider: nil) }
    await assertLookupRefused { try await fetchActor(at: try XCTUnwrap(URL(string: "https://127.0.0.1/users/maya")), using: StubRequest(), cacheProvider: nil) }
  }

  private func assertLookupRefused(with status: HTTPResponseStatus = .badRequest, line: UInt = #line, _ body: () async throws -> any APPublicActor) async {
    do {
      let actor = try await body()
      XCTFail("Accepted \(actor.actorID)", line: line)
    }
    catch {
      XCTAssertEqual((error as? APAbortError)?.status, status, "\(error)", line: line)
    }
  }

  func testSignatureHeaderParsing() throws {
    let reordered = try APSignatureHeader(#"signature="c2ln", headers="(request-target) Host", created=1, keyId="https://a.example/u#k""#)
    XCTAssertEqual(reordered.keyID, "https://a.example/u#k")
    XCTAssertEqual(reordered.headers, ["(request-target)", "host"])
    XCTAssertEqual(reordered.signature, "c2ln")

    for malformed in [
      "", "keyId", #"keyId="a"#, #"keyId="a",headers="b""#, #"keyId="",headers="b",signature="c""#,
      #"keyId="a",keyId="b",headers="date",signature="c""#
    ] {
      XCTAssertThrowsError(try APSignatureHeader(malformed), malformed)
    }
  }
}
