//
//  APPagedCollection.swift
//  ActivityPub
//
//  Ordered collections and their pages, as ActivityStreams 2.0 describes them.
//  Created 30/12/26.
//

import Foundation

// MARK: - APPagedCollection
/// An `OrderedCollection` that says how many items there are, and where its pages start. The items
/// are in the pages, ``APPagedCollectionPage``.
///
/// ``APCollectionPager`` makes both.
public struct APPagedCollection: APContent, Sendable {
  public var context: Either<String, [APActivityContexts.ContextItem]>? = .left("https://www.w3.org/ns/activitystreams")
  public let id: URL
  public var type: String = "OrderedCollection"
  public let totalItems: UInt
  public let first: URL
  public let last: URL?
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, totalItems, first, last
  }
  
  public init(id: URL, totalItems: UInt, first: URL, last: URL?) {
    self.id = id
    self.totalItems = totalItems
    self.first = first
    self.last = last
  }
}

// MARK: - APPagedCollectionPage
/// One `OrderedCollectionPage`. There is a `next` or `prev` only when there is such a page.
public struct APPagedCollectionPage<Item: Codable & Sendable>: APContent, Sendable {
  public var context: Either<String, [APActivityContexts.ContextItem]>?
  public let id: URL
  public var type: String = "OrderedCollectionPage"
  /// The `id` of the collection.
  public let partOf: URL
  /// How many items the collection has, in all of its pages.
  public let totalItems: UInt
  public let next: URL?
  public let prev: URL?
  public let orderedItems: [Item]
  
  public enum CodingKeys: String, CodingKey {
    case context = "@context"
    case id, type, partOf, totalItems, next, prev, orderedItems
  }
  
  public init(context: Either<String, [APActivityContexts.ContextItem]>? = .left("https://www.w3.org/ns/activitystreams"), id: URL, partOf: URL, totalItems: UInt, next: URL?, prev: URL?, orderedItems: [Item]) {
    self.context = context
    self.id = id
    self.partOf = partOf
    self.totalItems = totalItems
    self.next = next
    self.prev = prev
    self.orderedItems = orderedItems
  }
}

// MARK: - APCollectionPager
/// Makes a collection and its pages, so that their URLs and totals agree.
///
/// ```swift
/// let pager = APCollectionPager(id: followersURL, totalItems: 41, pageSize: 40)
/// pager.collection              // at /followers
/// pager.page(2, of: secondPage) // at /followers?page=2
/// ```
public struct APCollectionPager: Sendable {
  /// The URL the collection is served at.
  public let id: URL
  public let totalItems: UInt
  public let pageSize: UInt
  /// The highest page the server answers.
  public let maximumPage: UInt
  
  public init(id: URL, totalItems: UInt, pageSize: UInt, maximumPage: UInt = .max) {
    self.id = id
    self.totalItems = totalItems
    self.pageSize = max(pageSize, 1)
    self.maximumPage = max(maximumPage, 1)
  }
  
  /// The number of the last page. An empty collection has one page, without items.
  public var lastPage: UInt {
    let pages = totalItems / pageSize + (totalItems % pageSize == 0 ? 0 : 1)
    return min(max(pages, 1), maximumPage)
  }
  
  /// The URL of a page: the collection's, with `page` in its query.
  public func url(ofPage page: UInt) -> URL {
    guard var components = URLComponents(url: id, resolvingAgainstBaseURL: false) else {
      return id
    }
    
    components.queryItems = (components.queryItems ?? []).filter { $0.name != "page" } + [URLQueryItem(name: "page", value: "\(page)")]
    return components.url ?? id
  }
  
  public var collection: APPagedCollection {
    APPagedCollection(id: id, totalItems: totalItems, first: url(ofPage: 1), last: url(ofPage: lastPage))
  }
  
  /// A page of the collection. One past the end has no items and no `next`, and its `prev` is the
  /// last page there is.
  public func page<Item: Codable & Sendable>(_ page: UInt, of items: [Item]) -> APPagedCollectionPage<Item> {
    let page = max(page, 1)
    
    return APPagedCollectionPage(
      id: url(ofPage: page),
      partOf: id,
      totalItems: totalItems,
      next: page < lastPage ? url(ofPage: page + 1) : nil,
      prev: page > 1 ? url(ofPage: min(page - 1, lastPage)) : nil,
      orderedItems: items
    )
  }
}
