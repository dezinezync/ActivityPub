//
//  APWebFingerProfile.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 30/10/24.
//

import Foundation

public struct APWebFingerProfile: APContent, Sendable {
  public var subject: String
  /// Empty when the server sent none.
  public var aliases: [String]
  /// What the server says about the account, by URI. A value may be `null`.
  public var properties: [String: String?]?
  public var links: [Link]
  
  // Structure to represent each link in the "links" array of the JSON.
  public struct Link: APContent, Sendable {
    public var rel: String
    public var type: String?
    public var href: String?
    public var template: String?
    
    public init(rel: String, type: String? = nil, href: String? = nil, template: String? = nil) {
      self.rel = rel
      self.type = type
      self.href = href
      self.template = template
    }
  }
  
  public init(subject: String, aliases: [String], properties: [String: String?]? = nil, links: [Link]) {
    self.subject = subject
    self.aliases = aliases
    self.properties = properties
    self.links = links
  }
}

// MARK: - Decoding
extension APWebFingerProfile {
  /// Reads a profile. Of all its members RFC 7033 requires none, and `subject` is the only one needed
  /// here. A link that makes no sense is left out.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    
    self.init(
      subject: try values.decode(String.self, forKey: .subject),
      aliases: (try? values.decodeIfPresent([String].self, forKey: .aliases)) ?? [],
      properties: try? values.decodeIfPresent([String: String?].self, forKey: .properties),
      links: values.all(Link.self, .links)
    )
  }
}

extension APWebFingerProfile {
  /// The URL of the account's actor, in either of the media types ActivityPub has for it.
  var actorURL: String? {
    links.first { link in
      guard link.href != nil, let type = link.type?.lowercased() else {
        return false
      }
      
      return type.hasPrefix("application/activity+json")
        || type.hasPrefix("application/ld+json") && type.contains("https://www.w3.org/ns/activitystreams")
    }?.href
  }
}
