//
//  APActor.swift
//
//
//  Created by Nikhil Nigade on 16/08/24.
//

import Foundation

/// The ActivityStreams vocabulary.
public let APContextURL: URL = {
  guard let url = URL(string: "https://www.w3.org/ns/activitystreams") else {
    preconditionFailure("The ActivityStreams namespace is a valid URL")
  }
  
  return url
}()

public protocol ActorPublicKey {
  var id: String { get }
  var owner: String { get }
  var publicKeyPem: String { get }
}

public protocol APPublicActor: Sendable {
  associatedtype PubKey: ActorPublicKey
  
  var publicKey: PubKey { get }
  
  /// The actor's `id`: the URL that identifies it, as its server wrote it.
  var actorID: String { get }
  
  /// The account's name without its server, `maya`. Empty when the document has none.
  var preferredUsername: String { get }
  
  /// The name the account goes by. Empty when it has not set one.
  var name: String { get }
  
  /// Where what is for this account alone is delivered, as its server wrote it.
  var inboxURI: String? { get }
  
  /// Where what is for anyone on its server is delivered, if the server has such an inbox.
  var sharedInboxURI: String? { get }
  
  /// The account's picture, as its server wrote it.
  var avatarURI: String? { get }
}

public extension APPublicActor {
  var preferredUsername: String {
    ""
  }
  
  var name: String {
    ""
  }
  
  var inboxURI: String? {
    nil
  }
  
  var sharedInboxURI: String? {
    nil
  }
  
  var avatarURI: String? {
    nil
  }
}

// MARK: - APActor
public struct APActor: APPublicActor, APContent, Sendable {
  /// What kind of actor it is. ActivityStreams has the first five, and Mastodon takes no others.
  public enum ActorType: String, Codable, Sendable {
    case application = "Application"
    case group = "Group"
    case organization = "Organization"
    case person = "Person"
    case service = "Service"
    /// Not an ActivityStreams type: other servers refuse an actor that has it. It is here to read
    /// documents that have it. Use ``organization``.
    case team = "Team"
  }
  
  public var context: [APActorContexts.ContextItem]
  public var type: ActorType
  public var id: URL
  public var following: URL
  public var followers: URL
  public var liked: URL
  public var inbox: URL
  public var outbox: URL
  public var url: URL
  public var preferredUsername: String
  public var name: String
  public var summary: String
  public var icon: Icon?
  public var group: Bool?
  public var followersCount: UInt = 0
  public var followingCount: UInt = 0
  public var publicKey: APPublicKey
  /// Whether the actor's posts may be found by search. Leave it out unless the actor could choose.
  public var indexable: Bool?
  /// Whether the actor may be suggested to people. Leave it out unless the actor could choose.
  public var discoverable: Bool?
  public var manuallyApprovesFollowers: Bool = false
  public var memorial: Bool?
  public var endpoints: [String: URL] = [:]
  public var image: Icon?
  public var tag: [URL] = []
  public var attachment: [APActorAttachment] = []
  public var published: Date
  
  public var devices: URL?
  
  public var actorID: String {
    id.absoluteString
  }
  
  public var inboxURI: String? {
    inbox.absoluteString
  }
  
  public var sharedInboxURI: String? {
    endpoints["sharedInbox"]?.absoluteString
  }
  
  public var avatarURI: String? {
    icon?.url.absoluteString
  }
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case type, id, following, followers, liked, inbox, outbox, preferredUsername, name, summary, icon
    case group
    case followersCount, followingCount
    case publicKey
    case indexable, discoverable, manuallyApprovesFollowers, memorial, endpoints
    case url, image, tag, attachment, published
    case devices
  }
  
  public struct APPublicKey: ActorPublicKey, APContent, Sendable {
    public let id: String
    public let owner: String
    public let publicKeyPem: String
    
    public init(id: String, owner: String, publicKeyPem: String) {
      self.id = id
      self.owner = owner
      self.publicKeyPem = publicKeyPem
    }
  }
  
  public struct Icon: APContent, Sendable {
    public let type: String
    public let mediaType: String
    public let url: URL
    
    public init(type: String, mediaType: String, url: URL) {
      self.type = type
      self.mediaType = mediaType
      self.url = url
    }
    
    /// An image at `url`, with the media type its extension stands for: JPEG when it has none.
    public init(url: URL) {
      self.type = "Image"
      self.mediaType = APMediaType.type(of: url) ?? "image/jpeg"
      self.url = url
    }
  }
  
  public struct APActorAttachment: APContent, Sendable {
    public var type: String = "PropertyValue"
    public let name: String
    public let value: String
    
    public init(type: String = "PropertyValue", name: String, value: String) {
      self.type = type
      self.name = name
      self.value = value
    }
  }
  
  public init(context: [APActorContexts.ContextItem], type: APActor.ActorType, id: URL, following: URL, followers: URL, liked: URL, inbox: URL, outbox: URL, url: URL, preferredUsername: String, name: String, summary: String, icon: APActor.Icon? = nil, group: Bool? = nil, followersCount: UInt = 0, followingCount: UInt = 0, publicKey: APActor.APPublicKey, indexable: Bool? = nil, discoverable: Bool? = nil, manuallyApprovesFollowers: Bool = false, memorial: Bool? = nil, endpoints: [String : URL] = [:], image: APActor.Icon? = nil, tag: [URL] = [], attachment: [APActor.APActorAttachment] = [], published: Date, devices: URL? = nil) {
    self.context = context
    self.type = type
    self.id = id
    self.following = following
    self.followers = followers
    self.liked = liked
    self.inbox = inbox
    self.outbox = outbox
    self.url = url
    self.preferredUsername = preferredUsername
    self.name = name
    self.summary = summary
    self.icon = icon
    self.group = group
    self.followersCount = followersCount
    self.followingCount = followingCount
    self.publicKey = publicKey
    self.indexable = indexable
    self.discoverable = discoverable
    self.manuallyApprovesFollowers = manuallyApprovesFollowers
    self.memorial = memorial
    self.endpoints = endpoints
    self.image = image
    self.tag = tag
    self.attachment = attachment
    self.published = published
    self.devices = devices
  }
}

public struct APActorContexts: Codable {
  public var items: [ContextItem]
  
  public init(items: [APActorContexts.ContextItem]) {
    self.items = items
  }
  
  public enum ContextItem: Codable, Sendable {
    case string(String)
    case complex(ComplexContext)
    /// A few terms and what each stands for. A context should have those the document uses. A context
    /// of another server is read as this, without the terms that stand for an object.
    case terms([String: String])
    
    public init(from decoder: Decoder) throws {
      if let stringValue = try? decoder.singleValueContainer().decode(String.self) {
        self = .string(stringValue)
      }
      else {
        // A term may also stand for an object. Those are left out
        let values = try decoder.singleValueContainer().decode([String: APJSONValue].self)
        self = .terms(values.compactMapValues(\.text))
      }
    }
    
    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .string(let stringValue):
        try container.encode(stringValue)
      case .complex(let complexValue):
        try container.encode(complexValue)
      case .terms(let terms):
        try container.encode(terms)
      }
    }
  }
  
  /// The terms your documents add to ActivityStreams, and what each stands for. There are none until
  /// you give some: the namespace of your own properties is yours to name.
  ///
  /// ```swift
  /// APActorContexts.ContextItem.complex(.init(terms: [
  ///   "example": .name("https://example.com/ns#"),
  ///   "discoverable": .name("example:discoverable"),
  ///   "movedTo": .id(.init(id: "as:movedTo"))
  /// ]))
  /// ```
  ///
  /// When every term is a plain name, ``ContextItem/terms(_:)`` is shorter.
  public struct ComplexContext: Codable, Sendable {
    /// What a term stands for.
    public enum Term: Codable, Sendable {
      /// The property itself: `"schema:value"`.
      case name(String)
      /// A property whose value is a URL.
      case id(IDType)
      /// A property whose value is an ordered list.
      case list(IDContainer)
      
      public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        
        if let name = try? value.decode(String.self) {
          self = .name(name)
        }
        else if let list = try? value.decode(IDContainer.self) {
          self = .list(list)
        }
        else {
          self = .id(try value.decode(IDType.self))
        }
      }
      
      public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch self {
        case .name(let name):
          try container.encode(name)
        case .id(let id):
          try container.encode(id)
        case .list(let list):
          try container.encode(list)
        }
      }
    }
    
    public var terms: [String: Term]
    
    public init(terms: [String: Term] = [:]) {
      self.terms = terms
    }
    
    public init(from decoder: Decoder) throws {
      terms = try decoder.singleValueContainer().decode([String: Term].self)
    }
    
    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(terms)
    }
    
    public struct IDType: Codable, Sendable {
      public var id: String
      public var type: String = "@id"
      
      enum CodingKeys: String, CodingKey {
        case id = "@id"
        case type = "@type"
      }
      
      public init(id: String, type: String = "@id") {
        self.id = id
        self.type = type
      }
    }
    
    public struct IDContainer: Codable, Sendable {
      public var container: String = "@list"
      public var id: String
      
      enum CodingKeys: String, CodingKey {
        case id = "@id"
        case container = "@container"
      }
      
      public init(container: String = "@list", id: String) {
        self.container = container
        self.id = id
      }
    }
  }
}
