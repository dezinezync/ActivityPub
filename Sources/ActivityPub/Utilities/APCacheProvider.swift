//
//  APCacheProvider.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 01/10/25.
//

import Foundation

public protocol APCacheProvider {
  func getCachedActorProfile(for uri: String) async throws -> (any APPublicActor)?
  
  func cacheActorProfile(profile: any APPublicActor, uri: String) async throws
  
  /// Forgets the profile cached for `uri`, if there is one. Call this when an actor is deleted.
  ///
  /// Does nothing unless the conforming type implements it.
  func removeCachedActorProfile(for uri: String) async throws
}

public extension APCacheProvider {
  func removeCachedActorProfile(for uri: String) async throws { }
}
