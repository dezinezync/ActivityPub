//
//  JSONLDContentTypeMiddleware.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 17/08/24.
//

#if canImport(Vapor)
import Vapor

/// Gives the ActivityPub documents of its routes their `Content-Type`, and `Vary: Accept`.
///
/// A route may also answer with an error, a redirect, a page or some other kind of JSON. Those keep
/// the type they have: only a successful answer that is plain JSON, or has no type yet, is taken for
/// a document.
public final class JSONLDContentTypeMiddleware: AsyncMiddleware {
  public init() {
    
  }
  
  public func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
    let response = try await next.respond(to: request)
    response.headers.addVary("Accept")
    
    guard (200..<300).contains(response.status.code), response.body.count != 0 else {
      return response
    }
    
    let isDocument = switch response.headers.contentType {
    case nil:
      true
    case .some(let type):
      type.type.lowercased() == "application" && ["json", "activity+json", "ld+json"].contains(type.subType.lowercased())
    }
    
    if isDocument {
      response.headers.replaceOrAdd(name: .contentType, value: ACTIVITY_JSON_HEADER)
    }
    
    return response
  }
}
#endif
