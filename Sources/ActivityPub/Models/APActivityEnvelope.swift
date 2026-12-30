//
//  APActivityEnvelope.swift
//  ActivityPub
//
//  What an activity says about itself, read before anyone has verified who sent it.
//  Created 30/12/26.
//

import Foundation

/// The type, actor and object of an activity, as the request's body claims them.
///
/// ``APActivity`` decodes only the activities it has a model for. This reads any of them, which is
/// what choosing a key to check the signature with needs. Trust none of it until the signature is
/// verified.
public struct APActivityEnvelope: Decodable, Sendable {
  public let type: String?
  
  /// The actor's `id`.
  public let actor: String?
  
  /// The object's `id`, whether the activity has the object itself or only its URL.
  public let objectID: String?
  
  private enum CodingKeys: String, CodingKey {
    case type, actor, object
  }
  
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    type = try values.json(.type)?.text
    actor = Self.identifier(try values.json(.actor))
    objectID = Self.identifier(try values.json(.object))
  }
  
  /// Reads the activity in a request's `body`.
  /// - Throws: 400 when the body holds no JSON object, or one that is nested too deeply to be an
  ///   activity. Nothing else should parse such a body.
  public init(body: Data?) throws {
    do {
      let body = body ?? Data()
      try APJSONValue.checkDepth(of: body)
      self = try JSONDecoder().decode(Self.self, from: body)
    }
    catch {
      throw APAbortError(.badRequest, reason: "The body is not a readable activity.")
    }
  }
  
  /// Whether an actor is announcing that it has been deleted.
  ///
  /// The object has to be the actor itself. With a fragment it is something of the actor's, a key
  /// for one.
  public var isActorDeletion: Bool {
    guard type == "Delete", let actor, let objectID else {
      return false
    }
    
    return APIdentifier.areEqual(actor, objectID) && !objectID.contains("#")
  }
  
  private static func identifier(_ value: APJSONValue?) -> String? {
    switch value {
    case .string(let id):
      return id
    case .object(let object):
      return object["id"]?.text
    case nil, .null, .bool, .number, .array:
      return nil
    }
  }
}
