//
//  APMastodonProfile.swift
//
//
//  Created by Nikhil Nigade on 31/08/24.
//

import Foundation

/// An actor on another server, of any software.
///
/// Decoding needs only what federation cannot do without: `id`, `inbox` and `publicKey`. Servers
/// differ in everything else, so the rest is read in whatever shape it comes (see `init(from:)`).
/// A text property that is not optional is empty when the server left it out; `url` is then the `id`.
public struct APMastodonProfile: APPublicActor, APContent, Sendable {
  public var preferredUsername: String
  public var endpoints: Endpoints
  public var outbox: String
  public var summary: String
  public var url: String
  public var image: Media?
  public var manuallyApprovesFollowers: Bool?
  public var discoverable: Bool?
  public var icon: Media?
  public var tag: [Tag]?
  public var name: String
  public var featuredTags: String?
  public var type: String
  public var followers: String
  public var devices: String?
  public var id: String
  public var indexable: Bool?
  public var publicKey: PublicKey
  public var following: String
  public var memorial: Bool?
  public var published: String
  public var featured: String?
  public var attachment: [Attachment]
  public var inbox: String
  
  public var actorID: String {
    id
  }
  
  public struct Endpoints: APContent, Sendable {
    /// `nil` when the server has none.
    public var sharedInbox: String?
  }
  
  public struct Media: APContent, Sendable {
    public var type: String
    /// Empty when the server did not say.
    public var mediaType: String
    public var url: String
  }
  
  public struct PublicKey: ActorPublicKey, APContent, Sendable {
    public var id: String
    public var owner: String
    public var publicKeyPem: String
  }
  
  public struct Attachment: APContent, Sendable {
    public var type: String
    public var name: String
    public var value: String
  }
  
  public struct TypeIdPair: APContent, Sendable {
    public var type: String
    public var id: String
  }
  
  public struct FocalPoint: APContent, Sendable {
    public var container: String
    public var id: String
  }
  
  public struct Tag: APContent, Sendable {
    /// The tag's `id`, or its `href` when it has none, as a hashtag does. Empty without either.
    public let id: String
    public let type: String
    public let name: String?
    public let updated: Date?
    public let icon: Media?
  }
}

// MARK: - Decoding
extension APMastodonProfile {
  /// Reads an actor document leniently.
  ///
  /// A property that may be a string, an object or a list of either gives its first usable value.
  /// Anything else that is missing, `null` or of another type is left empty, and an entry of `tag`
  /// or `attachment` that makes no sense is left out.
  /// - Throws: when `id`, `inbox` or `publicKey` is missing.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let id = try values.json(.id)?.text, !id.isEmpty else {
      throw values.unusable(.id)
    }
    
    guard let inbox = try values.json(.inbox)?.link else {
      throw values.unusable(.inbox)
    }
    
    guard let publicKey = values.first(PublicKey.self, .publicKey) else {
      throw values.unusable(.publicKey)
    }
    
    self.id = id
    self.inbox = inbox
    self.publicKey = publicKey
    
    preferredUsername = try values.json(.preferredUsername)?.text ?? ""
    endpoints = values.first(Endpoints.self, .endpoints) ?? Endpoints(sharedInbox: nil)
    outbox = try values.json(.outbox)?.link ?? ""
    summary = try values.json(.summary)?.text ?? ""
    url = try values.json(.url)?.link ?? id
    image = values.first(Media.self, .image)
    manuallyApprovesFollowers = try values.json(.manuallyApprovesFollowers)?.flag
    discoverable = try values.json(.discoverable)?.flag
    icon = values.first(Media.self, .icon)
    tag = values.contains(.tag) ? values.all(Tag.self, .tag) : nil
    name = try values.json(.name)?.text ?? ""
    featuredTags = try values.json(.featuredTags)?.link
    type = try values.json(.type)?.text ?? ""
    followers = try values.json(.followers)?.link ?? ""
    devices = try values.json(.devices)?.link
    indexable = try values.json(.indexable)?.flag
    following = try values.json(.following)?.link ?? ""
    memorial = try values.json(.memorial)?.flag
    published = try values.json(.published)?.text ?? ""
    featured = try values.json(.featured)?.link
    attachment = values.all(Attachment.self, .attachment)
  }
}

extension APMastodonProfile.Endpoints {
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    sharedInbox = try values.json(.sharedInbox)?.link
  }
}

extension APMastodonProfile.Media {
  /// Reads an image object, or a bare URL.
  public init(from decoder: Decoder) throws {
    guard let values = try? decoder.container(keyedBy: CodingKeys.self) else {
      type = "Image"
      mediaType = ""
      url = try decoder.singleValueContainer().decode(String.self)
      return
    }
    
    // A `Link` has an `href` where an `Image` has a `url`.
    guard let url = try values.json(.url)?.link ?? (try? APJSONValue(from: decoder))?.link else {
      throw values.unusable(.url)
    }
    
    self.url = url
    type = try values.json(.type)?.text ?? "Image"
    mediaType = try values.json(.mediaType)?.text ?? ""
  }
}

extension APMastodonProfile.PublicKey {
  private enum OtherKeys: String, CodingKey {
    case controller
  }
  
  /// Reads a key. The security vocabulary has `controller` as a newer name for `owner`.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let others = try decoder.container(keyedBy: OtherKeys.self)
    
    guard let owner = try values.json(.owner)?.link ?? others.json(.controller)?.link else {
      throw values.unusable(.owner)
    }
    
    self.owner = owner
    id = try values.decode(String.self, forKey: .id)
    publicKeyPem = try values.decode(String.self, forKey: .publicKeyPem)
  }
}

extension APMastodonProfile.Attachment {
  /// Reads a profile field. One that is a link has its URL as the value.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    guard let name = try values.json(.name)?.text else {
      throw values.unusable(.name)
    }
    
    self.name = name
    type = try values.json(.type)?.text ?? "PropertyValue"
    value = try values.json(.value)?.text ?? (try? APJSONValue(from: decoder))?.link ?? ""
  }
}

extension APMastodonProfile.Tag {
  private enum OtherKeys: String, CodingKey {
    case href
  }
  
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let others = try decoder.container(keyedBy: OtherKeys.self)
    
    id = try values.json(.id)?.text ?? others.json(.href)?.link ?? ""
    type = try values.json(.type)?.text ?? ""
    name = try values.json(.name)?.text
    icon = values.first(APMastodonProfile.Media.self, .icon)
    
    // The decoder's own strategy first, which also reads back what `encode(to:)` wrote.
    if let date = try? values.decodeIfPresent(Date.self, forKey: .updated) {
      updated = date
    }
    else {
      updated = try values.json(.updated)?.text.flatMap(Self.date)
    }
  }
  
  /// Reads an ISO 8601 date, with or without fractions of a second.
  private static func date(from string: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    
    if let date = formatter.date(from: string) {
      return date
    }
    
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: string)
  }
}
