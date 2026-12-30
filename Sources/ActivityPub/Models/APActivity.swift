//
//  APActivity.swift
//  
//
//  Created by Nikhil Nigade on 22/08/24.
//

import Foundation

public protocol APActivityResponse: APContent {
  var context: [String] { get }
  var id: String { get }
  var type: APActivity.ActivityType { get }
  var actor: String { get }
  var object: Either<ActivityObject, URL> { get }
}

// Nested structure for the "object" part of the JSON.
public struct ActivityObject: APContent, Sendable {
  let id: String
  let type: APActivity.ActivityType
  let actor: String
  let object: String
  
  public init(id: String, type: APActivity.ActivityType, actor: String, object: String) {
    self.id = id
    self.type = type
    self.actor = actor
    self.object = object
  }
}

// MARK: - APActivity
public struct APActivity: APContent, Sendable {
  public enum ActivityType: String, Codable, Sendable {
    case comment = "Comment"
    case note = "Note"
    case create = "Create"
    case like = "Like"
    case emojiReact = "EmojiReact"
    case follow = "Follow"
    case block = "Block"
    case undo = "Undo"
    case delete = "Delete"
    /// sent when an object was edited
    case update = "Update"
    case tombstone = "Tombstone"
    /// sent as reply for a "follow" activity
    case accept = "Accept"
    case image = "Image"
    /// sent for boosts
    case announce = "Announce"
  }
  
  public var context: Either<String, [APActivityContexts.ContextItem]> = .right([
    .string("https://www.w3.org/ns/activitystreams"),
    .string("https://w3id.org/security/v1")
  ])
  public var id: String
  public var type: ActivityType
  public var actor: URL
  public var published: Date?
  public var to: [URL]?
  public var cc: [URL]?
  /// Top-level content field, used for EmojiReact activities (FEP-c0e0).
  public var content: String?
  public var object: Either<Object, Either<Tombstone, URL>>
  public var signature: Signature?
  
  /// Whether `to` or `cc` was there but could not be read. Such an activity may be meant for a few
  /// people only, so do not take what is left of its audience for all of it. It is not encoded.
  public internal(set) var hasUnreadableAudience = false

  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id
    case type
    case actor
    case published
    case to
    case cc
    case content
    case object
    case signature
  }
  
  public struct Object: APContent, Sendable {
    public var id: String
    public var type: ActivityType
    public var summary: String?
    public var inReplyTo: String?
    public var published: Date?
    /// When the object was last edited. Mastodon shows an edit only when it has this.
    public var updated: Date?
    public var url: URL?
    public var attributedTo: URL?
    public var to: [URL]?
    public var cc: [URL]?
    public var sensitive: Bool?
    public var atomUri: URL?
    public var inReplyToAtomUri: URL?
    public var conversation: String?
    public var content: String?
    public var contentMap: [String: String]?
    public var attachment: [APPost.Attachment]?
    public var tag: [Tag]?
    public var replies: Replies?
    // following two items used for `Undo` activity
    public var actor: URL?
    public var object: URL?
    
    /// Whether `to` or `cc` was there but could not be read, as ``APActivity/hasUnreadableAudience``.
    public internal(set) var hasUnreadableAudience = false
    
    public enum CodingKeys: String, CodingKey {
      case id, type, summary, inReplyTo, published, updated, url, attributedTo, to, cc, sensitive, atomUri, inReplyToAtomUri
      case conversation, content, contentMap, attachment, tag, replies, actor, object
    }
    
    public init(id: String, type: APActivity.ActivityType, summary: String? = nil, inReplyTo: String? = nil, published: Date? = nil, updated: Date? = nil, url: URL? = nil, attributedTo: URL? = nil, to: [URL]? = nil, cc: [URL]? = nil, sensitive: Bool? = nil, atomUri: URL? = nil, inReplyToAtomUri: URL? = nil, conversation: String? = nil, content: String? = nil, contentMap: [String : String]? = nil, attachment: [APPost.Attachment]? = nil, tag: [APActivity.Tag]? = nil, replies: APActivity.Replies? = nil, actor: URL? = nil, object: URL? = nil) {
      self.id = id
      self.type = type
      self.summary = summary
      self.inReplyTo = inReplyTo
      self.published = published
      self.updated = updated
      self.url = url
      self.attributedTo = attributedTo
      self.to = to
      self.cc = cc
      self.sensitive = sensitive
      self.atomUri = atomUri
      self.inReplyToAtomUri = inReplyToAtomUri
      self.conversation = conversation
      self.content = content
      self.contentMap = contentMap
      self.attachment = attachment
      self.tag = tag
      self.replies = replies
      self.actor = actor
      self.object = object
    }
  }
  
  public struct Tag: APContent, Sendable {
    public var type: String
    public var href: URL
    public var name: String
    
    public init(type: String, href: URL, name: String) {
      self.type = type
      self.href = href
      self.name = name
    }
  }
  
  public struct Replies: APContent, Sendable {
    public var id: String
    public var type: String
    /// The first page, or its URL. See ``APPost/Replies/first``.
    public var first: Either<URL, First>
    
    public init(id: String, type: String, first: APActivity.First) {
      self.id = id
      self.type = type
      self.first = .right(first)
    }
    
    public init(id: String, type: String = "OrderedCollection", first: URL) {
      self.id = id
      self.type = type
      self.first = .left(first)
    }
  }
  
  public struct First: APContent, Sendable {
    public var type: String
    public var next: URL
    public var partOf: URL
    public var items: [String]
    
    public init(type: String, next: URL, partOf: URL, items: [String]) {
      self.type = type
      self.next = next
      self.partOf = partOf
      self.items = items
    }
  }
  
  public struct Signature: APContent, Sendable {
    public var type: String
    public var creator: URL
    public var created: Date
    public var signatureValue: String
    
    public init(type: String, creator: URL, created: Date, signatureValue: String) {
      self.type = type
      self.creator = creator
      self.created = created
      self.signatureValue = signatureValue
    }
  }
  
  public init(context: Either<String, [APActivityContexts.ContextItem]> = .right([
    .string("https://www.w3.org/ns/activitystreams"),
    .string("https://w3id.org/security/v1")
  ]), id: String, type: APActivity.ActivityType, actor: URL, published: Date? = nil, to: [URL]? = nil, cc: [URL]? = nil, content: String? = nil, object: Either<APActivity.Object, Either<Tombstone, URL>>, signature: APActivity.Signature? = nil) {
    self.context = context
    self.id = id
    self.type = type
    self.actor = actor
    self.published = published
    self.to = to
    self.cc = cc
    self.content = content
    self.object = object
    self.signature = signature
  }
}

// MARK: - Tombstone
/// What is left of a deleted object.
public struct Tombstone: APContent, Sendable {
  public let id: String
  public let type: APActivity.ActivityType
  public let atomUri: String?
  
  public init(id: String, type: APActivity.ActivityType = .tombstone, atomUri: String? = nil) {
    self.id = id
    self.type = type
    self.atomUri = atomUri
  }
}

// MARK: - Decoding
extension APActivity {
  /// Reads an activity leniently.
  ///
  /// `to` and `cc` may be one value or a list, of URLs or of objects with an `id`. `object` may be a
  /// URL, an object, or a list, of which the first usable one counts; see ``Target``. Anything else
  /// that is missing or of an unexpected type is `nil`, and does not fail the activity.
  /// - Throws: when `id`, `actor` or `object` is missing or of no use, or `type` is not an
  ///   ``ActivityType``. ``APActivityEnvelope`` reads those of any activity.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let id = try values.json(.id)?.text, !id.isEmpty else {
      throw values.unusable(.id)
    }
    
    guard let type = try values.json(.type)?.activityType else {
      throw values.unusable(.type)
    }
    
    guard let actor = try values.identifier(.actor) else {
      throw values.unusable(.actor)
    }
    
    guard let target = values.first(Target.self, .object) else {
      throw values.unusable(.object)
    }
    
    self.init(
      id: id,
      type: type,
      actor: actor,
      published: try values.date(.published),
      to: try values.identifiers(.to),
      cc: try values.identifiers(.cc),
      content: try values.json(.content)?.text,
      object: target.value,
      signature: try? values.decodeIfPresent(Signature.self, forKey: .signature)
    )
    
    hasUnreadableAudience = try values.hasUnreadableAudience(.to) || values.hasUnreadableAudience(.cc)
    
    if let context = try? values.decode(Either<String, [APActivityContexts.ContextItem]>.self, forKey: .context) {
      self.context = context
    }
  }
  
  /// What an activity is about, told apart by what it says it is and not by what happens to decode:
  /// - text is a URL;
  /// - an object with the type `Tombstone` is a ``Tombstone``;
  /// - an object with another ``ActivityType`` is an ``Object``;
  /// - an object of any other type, or of none, is the URL in its `id`: a deleted `Person`, say.
  private struct Target: Decodable {
    let value: Either<Object, Either<Tombstone, URL>>
    
    private enum CodingKeys: String, CodingKey {
      case id, type
    }
    
    init(from decoder: Decoder) throws {
      if let text = try? decoder.singleValueContainer().decode(String.self) {
        guard let url = URL(string: text) else {
          throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "The object is not a URL"))
        }
        
        value = .right(.right(url))
        return
      }
      
      let values = try decoder.container(keyedBy: CodingKeys.self)
      
      switch try values.json(.type)?.activityType {
      case .tombstone:
        value = .right(.left(try Tombstone(from: decoder)))
      case .some:
        value = .left(try Object(from: decoder))
      case nil:
        guard let url = try values.identifier(.id) else {
          throw values.unusable(.id)
        }
        
        value = .right(.right(url))
      }
    }
  }
}

extension APActivity.Object {
  /// Reads an object leniently: anything that is missing or of an unexpected type is `nil`, and an
  /// entry of `tag` or `attachment` that makes no sense is left out. `id` is empty when there is none.
  /// - Throws: when `type` is not an ``APActivity/ActivityType``.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let type = try values.json(.type)?.activityType else {
      throw values.unusable(.type)
    }
    
    let attachments = values.all(APPost.Attachment.self, .attachment)
    let tags = values.all(APActivity.Tag.self, .tag)
    
    self.init(
      id: try values.json(.id)?.text ?? "",
      type: type,
      summary: try values.json(.summary)?.text,
      inReplyTo: try values.json(.inReplyTo)?.identifiers.first,
      published: try values.date(.published),
      updated: try values.date(.updated),
      url: try values.url(.url),
      attributedTo: try values.identifier(.attributedTo),
      to: try values.identifiers(.to),
      cc: try values.identifiers(.cc),
      sensitive: try values.json(.sensitive)?.flag,
      atomUri: try values.url(.atomUri),
      inReplyToAtomUri: try values.url(.inReplyToAtomUri),
      conversation: try values.json(.conversation)?.text,
      content: try values.json(.content)?.text,
      contentMap: try? values.decodeIfPresent([String: String].self, forKey: .contentMap),
      attachment: attachments.isEmpty ? nil : attachments,
      tag: tags.isEmpty ? nil : tags,
      replies: try? values.decodeIfPresent(APActivity.Replies.self, forKey: .replies),
      actor: try values.identifier(.actor),
      object: try values.identifier(.object)
    )
    
    hasUnreadableAudience = try values.hasUnreadableAudience(.to) || values.hasUnreadableAudience(.cc)
  }
}

extension Tombstone {
  /// Reads a tombstone. `id` is all it needs.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let id = try values.json(.id)?.text, !id.isEmpty else {
      throw values.unusable(.id)
    }
    
    self.init(id: id, atomUri: try values.json(.atomUri)?.link)
  }
}

private extension APJSONValue {
  /// The first type we have a name for. An object may have several.
  var activityType: APActivity.ActivityType? {
    for text in texts {
      if let type = APActivity.ActivityType(rawValue: text) {
        return type
      }
    }
    
    return nil
  }
}

// MARK: - APActivityContexts
public struct APActivityContexts: Codable, Sendable {
  public var items: [ContextItem]
  
  public enum ContextItem: Codable, Sendable {
    case string(String)
    case complex(ComplexContext)
    
    public init(from decoder: Decoder) throws {
      if let stringValue = try? decoder.singleValueContainer().decode(String.self) {
        self = .string(stringValue)
      }
      else {
        self = .complex(try ComplexContext(from: decoder))
      }
    }
    
    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .string(let stringValue):
        try container.encode(stringValue)
      case .complex(let complexValue):
        try container.encode(complexValue)
      }
    }
  }

  public struct ComplexContext: Codable, Sendable {
    public var ostatus: String?
    public var atomUri: String?
    public var inReplyToAtomUri: String?
    public var conversation: String?
    public var sensitive: String?
    public var toot: String?
    public var votersCount: String?
    /// LitePub namespace URI, required for EmojiReact (FEP-c0e0).
    public var litepub: String?
    /// EmojiReact type alias under the LitePub namespace.
    public var emojiReact: String?
    /// The type of a hashtag. ActivityStreams does not have it, so a document with one declares it.
    public var hashtag: String?
    public var blurhash: String?

    public enum CodingKeys: String, CodingKey {
      case ostatus, atomUri, inReplyToAtomUri, conversation, sensitive, toot, votersCount
      case litepub = "litepub"
      case emojiReact = "EmojiReact"
      case hashtag = "Hashtag"
      case blurhash
    }

    /// Standard OStatus/ActivityStreams context (default).
    public init(
      ostatus: String? = "http://ostatus.org#",
      atomUri: String? = "ostatus:atomUri",
      inReplyToAtomUri: String? = "ostatus:inReplyToAtomUri",
      conversation: String? = "ostatus:conversation",
      sensitive: String? = "as:sensitive",
      toot: String? = nil,
      votersCount: String? = nil,
      litepub: String? = nil,
      emojiReact: String? = nil,
      hashtag: String? = nil,
      blurhash: String? = nil
    ) {
      self.ostatus = ostatus
      self.atomUri = atomUri
      self.inReplyToAtomUri = inReplyToAtomUri
      self.conversation = conversation
      self.sensitive = sensitive
      self.toot = toot
      self.votersCount = votersCount
      self.litepub = litepub
      self.emojiReact = emojiReact
      self.hashtag = hashtag
      self.blurhash = blurhash
    }

    /// LitePub context for EmojiReact activities (FEP-c0e0).
    public static let litePub = ComplexContext(
      ostatus: nil,
      atomUri: nil,
      inReplyToAtomUri: nil,
      conversation: nil,
      sensitive: nil,
      litepub: "http://litepub.social/ns#",
      emojiReact: "litepub:EmojiReact"
    )

    /// What a post uses that ActivityStreams does not define: hashtags, `sensitive` and the blurhash
    /// of an image.
    public static let post = ComplexContext(
      ostatus: nil,
      atomUri: nil,
      inReplyToAtomUri: nil,
      conversation: nil,
      sensitive: "as:sensitive",
      toot: "http://joinmastodon.org/ns#",
      hashtag: "as:Hashtag",
      blurhash: "toot:blurhash"
    )
  }
}
