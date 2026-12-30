
# ActivityPub

A sparse implementation for handling and performing ActivityPub activities for Swift on Server using Vapor. 

------

### Installation 
To use with your Vapor project, add the following as the package dependency:
```
.package(url: "https://github.com/dezinezync/ActivityPub.git", branch: "main")

```

```
dependencies: [
  .product(name: "ActivityPub", package: "ActivityPub")
  ...
]
```

## Usage 

### JSONLD Middleware

For any of your routes where an external server may send a request for an ActivityPub/ActivityStream related content, it's best to use `"application/activity+json; charset=utf-8"` as the `Content-Type` header. 

This is a specific requirement for certain S2S communications when federating. 

There is a convinience `Middleware` included `JSONLDContentTypeMiddleware` for this purpose.

To setup:

```swift
func boot(routes: Vapor.RoutesBuilder) throws {
  let group = routes
    .grouped("posts")
    .grouped(JSONLDContentTypeMiddleware())

  group.get(":postID", "comments.json", use: getPostComments)
}
```

Every document from `/:postID/comments.json` will have the correct `Content-Type` header, and `Vary: Accept`. Errors, redirects, pages and other kinds of JSON keep the type they have.

A URL that also has a page can answer with either. Ask the `Accept` header which one the client wants:

```swift
guard req.headers.activityPubAccept.prefersActivityPub else {
  return try await page(for: post)
}
```

### Collections

Followers, outboxes and replies are an `OrderedCollection` with a total and the URL of its first page, and pages with the items. `APCollectionPager` makes both:

```swift
let pager = APCollectionPager(id: followersURL, totalItems: total, pageSize: 40)

guard let page else {
  return pager.collection
}

return pager.page(page, of: followers.map(\.uri))
```

### APAuthenticator 

`APAuthenticator` is an `AsyncRequestAuthenticator` for validating incoming requests to your ActivityPub server. All ActivityPub requests contain a signature header which we must validate in order to establish authenticity of the request. 

This involves the following steps:
- Extract and parse the signature header
- Fetch the actor's profile, and its public key, from the URL in the signature's `keyId`
- Validate the signature using the actor's public key

Any of these steps can fail (network error, invalid signature, invalid formatting, etc.), so this utility is designed to exit as early as possible.

Typically, the `/:username/inbox` route should assert this validation, so an example for the same will look as follows: 

```swift
let authGroup = routes
  .grouped(JSONLDContentTypeMiddleware())
  .grouped(APAuthenticator())

authGroup.post(":username", "inbox", use: postUserInbox)
```

`authenticating(request:cacheProvider:)` returns an `APVerifiedSigner`: the actor whose key signed the request. The signature only proves who *sent* the request, so before you act on the activity in its body, compare the two and refuse the request if they differ:

```swift
let signer = try await APAuthenticator().authenticating(request: req, cacheProvider: cacheProvider)

guard signer.isActor(activity.actor) else {
  throw Abort(.forbidden)
}
```

`signer.profile` is the actor's document, when it could be read.

An account that has been deleted cannot be looked up any more, and neither can its key. Pass `storedKey` to verify its last activities (`Delete` and `Undo` only) with the key you kept:

```swift
let signer = try await APAuthenticator().authenticating(request: req, cacheProvider: cacheProvider) { actorID in
  try await publicKeyPem(ofStoredActor: actorID)
}
```

Servers send these deletions to everyone they know. `try APActivityEnvelope(body: req.bodyData).isActorDeletion` tells you that a request is one before you verify it, so you can answer the ones about accounts you never knew without looking anything up.

The signature has to cover `(request-target)`, `host` and `date`, and `digest` when there is a body. The request target is checked against `uri` as it arrived, percent-encoding and query included, so return the raw one (`url` of a Vapor `Request`). The `Digest` is checked against `bodyData`, so collect a streamed body first.

### Outbound requests

URLs in this protocol come from other servers. Every request this package makes goes through `APOutboundURLGuard`, which accepts only `https` URLs on public hosts. Use it for your own requests too:

```swift
try APOutboundURLGuard.validate(url)
```

It checks the URL, not where it leads: turn redirects off in your HTTP client, or check each one, and give requests a timeout and a size limit. It does not resolve names, so a public name that points at a private address passes; block that at your firewall.

### APFederationHost

This is a utility class which provides the basic utilities for perform requests to other servers you wish to federate with. It handles the tasks of signing your request, executing it, for a single or multiple endpoints (think: shared inboxes across multiple servers).

It sends each request once and logs what fails. To do the sending yourself, with retries or a queue, sign with `APRequestSigner`. Encode the activity once, and send the very bytes you signed:

```swift
let signer = try APRequestSigner(keyID: "https://example.com/myactor#main-key", privateKeyPem: actor.privateKey)
let body = try APFederationHost.encoder.encode(activity)
let headers = try signer.headers(forPosting: body, to: inbox)
```

For this, your users (actors) will need to have their own public-private keypair. The `ActivityPubKeyManager` utility class can aid with this, generating keys compliant with the ActivityPub requirements. 

```swift

let keyPair = try ActivityPubKeyManager.generateRSAKeyPair()

actor.pubKey = keyPair.publicKey
actor.privKey = keyPair.privateKey

try await actor.saveToDatabase()

// At a later epoch 

let activity = APActivity(...)

try await apFederation.federate(
  object: activity, 
  to: [...], 
  actorKeyId: "https://example.com/myactor#main-key", 
  actorPrivateKey: actor.privateKey, 
  req
)
```

In the above example, please ensure `https://example.com/myactor` resolves with a valid `APActor` response, which lists the actor's public key. Other servers will query this URL to fetch the actor's public key for validating your requests. 

### Fetching Remote Actors

The `APUtilities` file contains a convinience function to fetch an actor profile from any source. 

```swift
let actor: (any APPublicActor) = try await fetchActorProfile(from actorURL: "https://social.dezinezync.com/@nikhil", using: req) 
```

It finds the profile with WebFinger, from the name at the end of the URL. When you have the actor's `id` already, from the `attributedTo` of a post for one, use `fetchActor(at:using:cacheProvider:)`: on many servers that URL has no name in it.

In the above example, the resulting value will either be an instance of `APActor` or `APMastodonProfile`. What both have is on `APPublicActor`: `actorID`, `preferredUsername`, `name`, `inboxURI`, `sharedInboxURI`, `avatarURI` and `publicKey`. Cast only for the rest. 

`APMastodonProfile` reads actors of any server software. Only `id`, `inbox` and `publicKey` are required. A text property that is not optional is empty when the server left it out, so check before you use one.

### Your own terms

A document with properties that ActivityStreams does not define has to say what they stand for. Name them in the `context` of your actor. The package adds none of its own:

```swift
context: [
  .string("https://www.w3.org/ns/activitystreams"),
  .string("https://w3id.org/security/v1"),
  .terms(["example": "https://example.com/ns#", "studio": "example:studio"])
]
```

Use `.complex(.init(terms:))` when a term stands for a URL or a list.

### Miscellaneous 

- `HTTPMediaType` is extended to include common content-types like `ld+json`, `jrd+json`, and `activity+json`. 
- `Either<L,R>` is included, based on https://github.com/swiftlang/swift/blob/main/stdlib/public/core/EitherSequence.swift
- `APWebFingerProfile` struct should be used when querying a `webfinger` reponse from a server. 

#### Your Server

A few key routes your server should implement so other servers in the network can find information about your setup more easily:

- `/nodeinfo/2.0`: Route resolving standardised metadata about your server. [Ref](https://nodeinfo.diaspora.software)
- `.well-known/nodeinfo`: This route should resolve with the following JSON pointing to `/nodeinfo/2.0`:
```json
{
  "links":
  [
    {
      "rel": "http://nodeinfo.diaspora.software/ns/schema/2.0",
      "href": "https://yourtld.com/nodeinfo/2.0"
    }
  ]
}
```

- `/webfinger`: Route resolving information of the queried user. [Ref](https://webfinger.net/spec/)

- `/hostmeta`: A JRD document which vendors metadata about this specific host. This route is used for querying the `webfinger` for your server.
```xml
<?xml version="1.0" encoding="UTF-8"?>
<XRD xmlns="http://docs.oasis-open.org/ns/xri/xrd-1.0">
  <Link rel="lrdd" template="https://yourtld.com/.well-known/webfinger?resource={uri}"/>
</XRD>
```

- `/shared/inbox`: A shared inbox which other servers can use to notify of activity updates (including edits, and deletions).

#### Core ActivityPub

There is an effort to convert this package into a core ActivityPub implementation such that it can be used for all S2S and C2S Swift based implmentations agnostic of the networking provider/layer. 

It is not there yet: the package still depends on Vapor. A compatability file should be introduced on your Vapor based projects with something similar to the following:
<details>
<summary>ActivityPub+Extensions.swift</summary>

```swift
import Foundation
import ActivityPub
import Vapor

// MARK: - Response Encoding
protocol APResponseEncodable: AsyncResponseEncodable where Self: Content {
  
}

extension APResponseEncodable {
  public func encodeResponse(for request: Request) async throws -> Response {
    let encoder = try ContentConfiguration.global.requireEncoder(for: .activityJSON)
    var headers = HTTPHeaders()
    var byteBuffer = ByteBuffer()
    
    try encoder.encode(self, to: &byteBuffer, headers: &headers)

    headers.remove(name: .contentType)
    headers.add(name: .contentType, value: "application/activity+json")
    return Response(status: .ok, headers: headers, body: Response.Body(buffer: byteBuffer))
  }
}

// MARK: - Client Response

extension ClientResponse: @retroactive APNetworkingResponse {
 public var contentType: HTTPMediaType {
   self.content.contentType ?? .any
  }
}

// MARK: - Request

extension Request: @retroactive APNetworkingRequest {
  // MARK: Network Requests
  public func get(_ url: any CustomStringConvertible, headers: NIOHTTP1.HTTPHeaders) async throws -> (any ActivityPub.APNetworkingResponse, ByteBuffer?) {
    let uri: URI
    
    if let url = url as? URI {
      uri = url
    }
    else if let url = url as? String {
      uri = URI(string: url)
    }
    else if let url = url as? URL {
      uri = URI(string: url.absoluteString)
    }
    else {
      throw Abort(.internalServerError, reason: "Failed to form URI during GET request in protocol conformance from type: \(url.self)")
    }
    
    let res = try await client.get(uri, headers: headers)
    
    return (res, res.body)
  }
  
  public func post<C>(_ url: any CustomStringConvertible, headers: HTTPHeaders, body: C, contentType: HTTPMediaType) async throws -> (any APNetworkingResponse, ByteBuffer?) where C : Content {
    let uri: URI
    
    if let url = url as? URI {
      uri = url
    }
    else if let url = url as? String {
      uri = URI(string: url)
    }
    else if let url = url as? URL {
      uri = URI(string: url.absoluteString)
    }
    else {
      throw Abort(.internalServerError, reason: "Failed to form URI during POST request in protocol conformance from type: \(url.self)")
    }
    
    let res = try await client.post(uri, headers: headers, beforeSend: { req in
      try req.content.encode(body, as: contentType)
    })
    
    return (res, res.body)
  }
  
  // Signed activities are sent with this one. Send the bytes and the headers as they are: the signature
  // covers them. `client` follows redirects by default, so turn that off when you configure the app:
  // `app.http.client.configuration.redirectConfiguration = .disallow`
  public func post(_ url: any CustomStringConvertible, headers: HTTPHeaders, data: Data) async throws -> (any APNetworkingResponse, ByteBuffer?) {
    let url = try APOutboundURLGuard.validate(url.description, allowInsecure: allowsInsecureRequests)
    
    let res = try await client.post(URI(string: url.absoluteString), headers: headers, beforeSend: { req in
      req.body = ByteBuffer(data: data)
    })
    
    return (res, res.body)
  }
  
  // MARK: Encoding
  public var contentType: HTTPMediaType? {
    self.content.contentType
  }
  
  public func encode<C>(_ content: C, as contentType: HTTPMediaType) throws where C : Content {
    try self.content.encode(content, as: contentType)
  }
  
  // MARK: Attributes
  public var bodyData: Data? {
    self.body.data.map { Data(buffer: $0) }
  }
  
  public var uri: any CustomStringConvertible {
    get {
      self.url
    }
    set(newValue) {
      if let newValue = newValue as? URI {
        self.url = newValue
      }
      else if let newValue = newValue as? String {
        self.url = URI(string: newValue)
      }
      else { }
    }
  }
  
  public var resourceURL: URL? {
    URL(string: self.url.string)
  }
}
```
</details> 

#### Breaking changes

Since `a64a8d2`:

- `APNetworkingRequest` requires `bodyData`: the request's body as it was received, or `nil`. It also has `allowsInsecureRequests`, which is `false` unless you implement it.
- `APNetworkingRequest` also has `getFromHost(of:headers:)`, for actors and keys. Its default calls `get`, so nothing breaks, but implement it if your client follows redirects: such a document must not come from another host.
- `APCacheProvider` has `removeCachedActorProfile(for:)`, for actors that are deleted. Its default does nothing.
- `APPublicActor` requires `actorID`, and now inherits from `Sendable`.
- `APAuthenticator.authenticating(request:cacheProvider:)` returns an `APVerifiedSigner`, which you may ignore. It refuses requests it used to accept: without a `Digest` that matches the body, with a signature that does not cover `(request-target)`, `host`, `date` and `digest`, dated more than an hour ahead, or signed with a key that is not the actor's own.
- `APAuthenticator.signatureRegExp` is gone. The header is parsed, not matched.
- `APMastodonProfile.Endpoints.sharedInbox` is optional.
- Requests to anything but `https` on a public host are refused (`APOutboundURLGuard`).
- `APActivity` and `APActivity.Object` decode what they used to refuse. No signature changed, but what you get may have:
  - A `Tombstone` object is `.right(.left(tombstone))`. It used to be `.left(object)`.
  - An object of a type `ActivityType` does not have (a `Person` in a `Delete`, an `Article`) is `.right(.right(url))`, the URL in its `id`. It used to fail the activity.
  - Of a list of objects, you get the first usable one.
  - A property that is missing or of an unexpected type is `nil`, and no longer fails the object. `to`, `cc`, `attributedTo`, `inReplyTo`, `url`, `tag` and `attachment` may each be one value or a list. An embedded object without an `id` has an empty one.
  - An `id`, a type or a URL is looked for at most four lists or objects down.
  - Only an activity without a usable `id`, `actor` or `object`, or of a type `ActivityType` does not have, still throws. `APActivityEnvelope`, which now has the `id` too, reads the basics of those.
  - `hasUnreadableAudience`, on both, says that a `to` or `cc` was there but could not be read. Do not take such a thing for public.
- `APActivityEnvelope` accepts a list as `actor` or `object`, and reads the first one that has an `id`. It used to refuse the activity.
- `APPost.Attachment` needs only a `url`: `mediaType` and `blurhash` are empty when the server sent none.
- `fetchActorProfile` takes the profile only from the server its WebFinger names, and holds its `id` to the URL it came from after redirects. When you already have an actor's `id`, use the new `fetchActor(at:using:cacheProvider:)`, which needs no WebFinger.
- Decode other JSON from another server with the new `APDocument.decode(_:from:using:)`, which refuses a document that is nested too deeply to parse safely.
- `APActivity.ActivityType` has a new case, `update`. A `switch` over it without a `default` needs one more case, and an `Update` now decodes where it used to throw.
- `APPost.summary` is optional: leave it out unless it is a content warning, because Mastodon hides the post behind it. `APPost` also has `context`, `contentMap`, `to`, `cc` and `sensitive`, all optional in its initialiser. It now reads and writes `@context`; one that is missing or in an unknown form is `nil`, and never fails the post. `APActivity.Object` has `updated`.
- `fetchActorProfile` asks `/.well-known/webfinger` first, and reads `/.well-known/host-meta` only when that fails. When both fail you get what WebFinger answered, a 404 for one, where it used to be 400.
- `APWebFingerProfile` decodes without `aliases` (an empty list) or `links`, and leaves out a link it cannot read. It has `properties`.
- `APFederationHost.notify` takes any 2xx for success. It used to take 200 and 201 for failures.
- `APActor.ActorType` has the ActivityStreams types it did not have: `application`, `group`, `organization` and `service`. A `switch` over it without a `default` needs four more cases. `team` is still there to read old documents, but do not send it: it is not an ActivityStreams type, and Mastodon refuses the actor.
- `APActor`'s `group`, `indexable`, `discoverable` and `memorial` are optional, and left out when they are `nil`. Their defaults were `false`, `true`, `true` and `false`, which said that every actor had agreed to be found. Pass a value if yours can choose.
- `APActor.Icon(url:)` keeps the URL as it is. It used to add `.jpeg` to one without an extension. Its `mediaType` is a real one: `image/jpeg` for `.jpg`, not `image/jpg`.
- `APActorContexts.ContextItem` has a new case, `terms`, for a context of only the terms a document uses.
- `APPost.Replies.first` and `APActivity.Replies.first` are `Either<URL, …>`: a URL, or the page as before. The initialisers that take a page are still there. An empty page inside a post says that it has no replies, so prefer the URL.
- `APPost.Attachment` leaves out an empty `mediaType` or `blurhash`, and has `width` and `height`. `APPost` has `tag` and `emojiReactions`. All of these are optional in the initialisers.
- `JSONLDContentTypeMiddleware` is an `AsyncMiddleware`. It sets the type of successful JSON answers only. It used to set it on every answer, errors and pages too.
- `APFollowers`, `APFollowing`, `APLiked`, `APOutbox` and `APPostComments` are deprecated: they put the items in the collection itself, and call that the first page. Use `APCollectionPager`.
- `APNetworkingRequest` requires `post(_:headers:data:)`, and has no default for it: your conformance does not compile until you write one, also on a Vapor `Request`. `APFederationHost` delivers signed activities with it, and no longer with `post(_:headers:body:contentType:)`, which encodes the body again after it was signed. So what you do in that one does not protect deliveries unless you do it here too. Yours has to: send `data` and `headers` unchanged; refuse the URLs you do not want to reach, with `APOutboundURLGuard` or your own check; and use a client that follows no redirects, because a redirect leads to an address that was not checked. Vapor's `client` follows them by default. See the example above.
- `APAuthenticator` checks `(request-target)` against `uri` as it arrived: the path with its percent-encoding, and the query. It used the decoded path of `resourceURL`, without the query, so it refused correct signatures for a path such as `/ap/the%20potters/inbox`. `uri` has to be the raw request target. A signature that leaves out the query of a URL that has one is now refused, so give your inboxes URLs without one: some servers leave it out.
- `APFederationHost.notify` takes `headers:` and `body:` in place of `digest:`, `dateHeader:`, `signature:` and `content:`. The activity used to be encoded twice, once to sign and once to send, and the two could differ. Outside the package nobody could make or subclass `APFederationHost` until now, because it had no public initialiser. It has one.
- `APFederationHost` signs with `APRequestSigner`. The `Host` has the port when it is not the usual one, and the signature covers the query of the inbox's URL. Neither was so before. It no longer logs signatures, digests or what the other server answered.
- `ActivityPubKeyManager.generateECDSAKeyPair()` is deprecated. It is `generateRSAKeyPair()` now, which is what it always made.
- `APActorContexts.ComplexContext` has `terms`, which you supply, and none by default. It had a property for each of some thirty terms in a namespace of Incise's, which said that your properties were defined there. A context that is read is always `.string` or `.terms`.
- `HTTPResponseStatus` is no longer `Comparable`. It is a type of Swift NIO's, and the conformance reached every module that imported this one. Compare `status.code`.
- `APPublicActor` has `preferredUsername`, `name`, `inboxURI`, `sharedInboxURI` and `avatarURI`. All have defaults, so nothing breaks, but a type of your own should implement them.
- `Data.sha256Data()`, `APNetworkingContent`, `APInbox`, `APInboxItem`, `APMastodonProfile.TypeIdPair` and `APMastodonProfile.FocalPoint` are deprecated. Nothing used them.
- Swift Crypto is required from version 3.12.3, where it was a branch. A project that depends on another 3.x version now resolves.

#### Contributions

Your contributions for extending the source, documentation, bug fixes, etc. are always welcome. Remember to be kind to the contributors, maintainers, and others who are all trying to make things better, one utf8 character slice at a time ;)

#### License

MIT License. Please see the `LICENSE` file for full details. 

