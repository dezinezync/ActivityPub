//
//  APFollowers.swift
//  
//
//  Created by Nikhil Nigade on 17/08/24.
//

import Foundation

// MARK: - APFollowers
@available(*, deprecated, message: "Its first page is the collection itself, which other servers cannot follow. Use APCollectionPager")
public struct APFollowers: APOrderedCollection, APContent, Sendable {
  public typealias Item = APFollower
  
  public let context: URL = APContextURL
  
  public let id: URL
  
  public let type: String = "OrderedCollection"
  
  public let totalItems: UInt
  
  public let current: UInt
  
  public let first: URL
  
  public let last: URL
  /// URL to the actor's root
  public let partOf: URL
  /// Should only be included if page is defined
  public let orderedItems: [Item]?
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, totalItems, current, first, last, partOf, orderedItems
  }
  
  public init(id: URL, totalItems: UInt, current: UInt, first: URL, last: URL, partOf: URL, orderedItems: [Item]?) {
    self.id = id
    self.totalItems = totalItems
    self.current = current
    self.first = first
    self.last = last
    self.partOf = partOf
    self.orderedItems = orderedItems
  }
}

// MARK: - APFollowing
@available(*, deprecated, message: "Its first page is the collection itself, which other servers cannot follow. Use APCollectionPager")
public struct APFollowing: APOrderedCollection, APContent, Sendable {
  public typealias Item = APFollower
  
  public let context: URL = APContextURL
  
  public let id: URL
  
  public let type: String = "OrderedCollection"
  
  public let totalItems: UInt
  
  public let current: UInt
  
  public let first: URL
  
  public let last: URL
  /// URL to the actor's root
  public let partOf: URL
  
  /// Should only be included when page is defined
  public let orderedItems: [Item]?
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, totalItems, current, first, last, partOf, orderedItems
  }
  
  public init(id: URL, totalItems: UInt, current: UInt, first: URL, last: URL, partOf: URL, orderedItems: [Item]?) {
    self.id = id
    self.totalItems = totalItems
    self.current = current
    self.first = first
    self.last = last
    self.partOf = partOf
    self.orderedItems = orderedItems
  }
}

// MARK: - APLiked
/// Specifically a property of actors. This is a collection of Like activities performed by the actor, added to the collection as a side effect of delivery to the outbox.
@available(*, deprecated, message: "Its first page is the collection itself, which other servers cannot follow. Use APCollectionPager")
public struct APLiked: APOrderedCollection, APContent, Sendable {
  public typealias Item = APPost
  
  public let context: URL = APContextURL
  
  public let id: URL
  
  public let type: String = "OrderedCollection"
  
  public let totalItems: UInt
  
  public let current: UInt
  
  public let first: URL
  
  public let last: URL
  /// URL to the actor's root
  public let partOf: URL
  /// Should only be included if page is defined
  public let orderedItems: [Item]?
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, totalItems, current, first, last, partOf, orderedItems
  }
  
  public init(id: URL, totalItems: UInt, current: UInt, first: URL, last: URL, partOf: URL, orderedItems: [Item]?) {
    self.id = id
    self.totalItems = totalItems
    self.current = current
    self.first = first
    self.last = last
    self.partOf = partOf
    self.orderedItems = orderedItems
  }
}

// MARK: - APFollower
public struct APFollower: APItem, APContent, Sendable {
  public let id: URL
  
  public var type = "Person"
  
  public let preferredUsername: String
  
  public let inbox: URL?
  
  public let outbox: URL?
  
  public let icon: [URL]
  
  public init(id: URL, preferredUsername: String, inbox: URL?, outbox: URL?, icon: [URL]) {
    self.id = id
    self.preferredUsername = preferredUsername
    self.inbox = inbox
    self.outbox = outbox
    self.icon = icon
  }
}

// MARK: - APPost
public struct APPost: APItem, APContent, Sendable {
  /// Set this on a post that is a document of its own. Inside an activity or a collection it is
  /// `nil`, and left out: the document around it has one.
  public var context: Either<String, [APActivityContexts.ContextItem]>?
  public let id: URL
  public var type: String = "Note"
  public let url: URL
  public let attributedTo: URL
  public let content: String
  /// The content by language.
  public let contentMap: [String: String]?
  public let published: Date
  public let to: [URL]?
  public let cc: [URL]?
  public let sensitive: Bool?
  /// A content warning. Mastodon hides the post behind it, so leave it out when there is none.
  public let summary: String?
  public let replies: Replies
  public let attachment: [Attachment]
  /// Its hashtags and mentions.
  public let tag: [APActivity.Tag]?
  /// The collection of emoji reactions to it (FEP-c0e0).
  public let emojiReactions: URL?
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, url, attributedTo, content, contentMap, published, to, cc, sensitive, summary, replies, attachment, tag, emojiReactions
  }
  
  public struct Attachment: APContent, Sendable {
    public let type: String
    public let url: URL
    /// Empty when it is not known. It is left out then.
    public let mediaType: String
    /// What the image shows, for people who cannot see it.
    public let name: String?
    /// Empty when there is none. It is left out then.
    public let blurhash: String
    /// In pixels.
    public let width: Int?
    /// In pixels.
    public let height: Int?
    
    public enum CodingKeys: String, CodingKey {
      case type, url, mediaType, name, blurhash, width, height
    }
    
    public init(type: String, url: URL, mediaType: String, name: String?, blurhash: String = "", width: Int? = nil, height: Int? = nil) {
      self.type = type
      self.url = url
      self.mediaType = mediaType
      self.name = name
      self.blurhash = blurhash
      self.width = width
      self.height = height
    }
    
    public func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(type, forKey: .type)
      try container.encode(url, forKey: .url)
      try container.encodeIfPresent(mediaType.isEmpty ? nil : mediaType, forKey: .mediaType)
      try container.encodeIfPresent(name, forKey: .name)
      try container.encodeIfPresent(blurhash.isEmpty ? nil : blurhash, forKey: .blurhash)
      try container.encodeIfPresent(width, forKey: .width)
      try container.encodeIfPresent(height, forKey: .height)
    }
  }
  
  public struct Replies: APContent, Sendable {
    public let id: URL
    public var type: String = "Collection"
    /// The first page, or its URL. Send the URL unless the page has all the first replies: a server
    /// takes a page that is there for what it says, and an empty one for no replies.
    public let first: Either<URL, APCollectionPage>
    
    public init(id: URL, type: String = "Collection", first: APCollectionPage) {
      self.id = id
      self.type = type
      self.first = .right(first)
    }
    
    public init(id: URL, type: String = "OrderedCollection", first: URL) {
      self.id = id
      self.type = type
      self.first = .left(first)
    }
  }
  
  public init(context: Either<String, [APActivityContexts.ContextItem]>? = nil, id: URL, type: String = "Note", url: URL, attributedTo: URL, content: String, contentMap: [String: String]? = nil, published: Date, to: [URL]? = nil, cc: [URL]? = nil, sensitive: Bool? = nil, summary: String? = nil, replies: Replies, attachment: [Attachment], tag: [APActivity.Tag]? = nil, emojiReactions: URL? = nil) {
    self.context = context
    self.id = id
    self.type = type
    self.url = url
    self.attributedTo = attributedTo
    self.content = content
    self.contentMap = contentMap
    self.published = published
    self.to = to
    self.cc = cc
    self.sensitive = sensitive
    self.summary = summary
    self.replies = replies
    self.attachment = attachment
    self.tag = tag
    self.emojiReactions = emojiReactions
  }
}

public struct APCollectionPage: APContent, Sendable {
  public var type: String = "CollectionPage"
  public let next: URL
  public let partOf: URL
  public var items: [String] = []
  
  public init(type: String = "CollectionPage", next: URL, partOf: URL, items: [String] = []) {
    self.type = type
    self.next = next
    self.partOf = partOf
    self.items = items
  }
}

// MARK: - Decoding
extension APPost {
  /// Reads a post. A `@context` that is missing, or is in a form we have no use for, is `nil`: other
  /// servers put whole vocabularies in it, and it says nothing about the post. An addressing, a
  /// language map or a flag that cannot be read is `nil` as well.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    self.init(
      context: try? values.decodeIfPresent(Either<String, [APActivityContexts.ContextItem]>.self, forKey: .context),
      id: try values.decode(URL.self, forKey: .id),
      type: try values.decode(String.self, forKey: .type),
      url: try values.decode(URL.self, forKey: .url),
      attributedTo: try values.decode(URL.self, forKey: .attributedTo),
      content: try values.decode(String.self, forKey: .content),
      contentMap: try? values.decodeIfPresent([String: String].self, forKey: .contentMap),
      published: try values.decode(Date.self, forKey: .published),
      to: try? values.decodeIfPresent([URL].self, forKey: .to),
      cc: try? values.decodeIfPresent([URL].self, forKey: .cc),
      sensitive: try? values.decodeIfPresent(Bool.self, forKey: .sensitive),
      summary: try values.decodeIfPresent(String.self, forKey: .summary),
      replies: try values.decode(Replies.self, forKey: .replies),
      attachment: try values.decode([Attachment].self, forKey: .attachment),
      tag: values.contains(.tag) ? values.all(APActivity.Tag.self, .tag) : nil,
      emojiReactions: try? values.url(.emojiReactions)
    )
  }
}

extension APPost.Attachment {
  /// Reads an attachment. Only `url` has to be there: not every server sends a blurhash, and a link
  /// has no media type.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let url = try values.url(.url) else {
      throw values.unusable(.url)
    }
    
    self.init(
      type: try values.json(.type)?.text ?? "Document",
      url: url,
      mediaType: try values.json(.mediaType)?.text ?? "",
      name: try values.json(.name)?.text,
      blurhash: try values.json(.blurhash)?.text ?? "",
      width: try? values.decodeIfPresent(Int.self, forKey: .width),
      height: try? values.decodeIfPresent(Int.self, forKey: .height)
    )
  }
}
