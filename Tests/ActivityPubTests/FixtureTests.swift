//
//  FixtureTests.swift
//  ActivityPub
//
//  Decodes every document in Fixtures and checks what an app reads from it. The documents are
//  hand-written approximations of what other servers send, not captured payloads. See their README.
//  Created 2026-12-30.
//

import XCTest
@testable import ActivityPub

/// The documents in `Fixtures`.
enum Fixture {
  static let servers = ["akkoma", "gotosocial", "lemmy", "mastodon", "misskey", "peertube", "pixelfed", "wordpress"]

  private static var folder: URL? {
    Bundle.module.resourceURL?.appendingPathComponent("Fixtures")
  }

  /// The names of a server's documents, without their extension.
  static func names(of server: String) throws -> [String] {
    let folder = try XCTUnwrap(folder).appendingPathComponent(server)

    return try FileManager.default.contentsOfDirectory(atPath: folder.path)
      .filter { $0.hasSuffix(".json") }
      .map { String($0.dropLast(5)) }
      .sorted()
  }

  static func data(_ server: String, _ name: String) throws -> Data {
    try Data(contentsOf: try XCTUnwrap(folder).appendingPathComponent("\(server)/\(name).json"))
  }

  static func decode<T: Decodable>(_ type: T.Type, _ server: String, _ name: String) throws -> T {
    try APDocument.decode(type, from: data(server, name))
  }
}

final class FixtureTests: XCTestCase {
  /// What the object of an activity was read as.
  private enum Object: Equatable {
    case url(String)
    case tombstone(String)
    case object(String, APActivity.ActivityType)

    init(_ object: Either<APActivity.Object, Either<Tombstone, URL>>) {
      switch object {
      case .left(let object):
        self = .object(object.id, object.type)
      case .right(.left(let tombstone)):
        self = .tombstone(tombstone.id)
      case .right(.right(let url)):
        self = .url(url.absoluteString)
      }
    }
  }

  private struct Expected {
    let server: String
    let name: String
    let type: APActivity.ActivityType
    let actor: String
    let object: Object
    /// Whether the activity says that everyone may see it.
    var isPublic = false
    /// What a reaction is with.
    var content: String?
  }

  private static let post = "https://incise.app/ap/owner/posts/42"
  private static let owner = "https://incise.app/ap/owner"
  private static let everyone = "https://www.w3.org/ns/activitystreams#Public"

  private static let mastodon = "https://mastodon.example/users/maya"
  private static let misskey = "https://misskey.example/users/9abc"
  private static let akkoma = "https://akkoma.example/users/maya"
  private static let goToSocial = "https://gts.example/users/maya"
  private static let pixelfed = "https://pixelfed.example/users/maya"
  private static let lemmy = "https://lemmy.example/u/maya"
  private static let peerTube = "https://peertube.example/accounts/maya"
  private static let wordPress = "https://blog.example/?author=1"

  /// The comment on our post that each server's `note`, `create` and `update` are about.
  private static let notes: [(server: String, actor: String, id: String, attachments: [String])] = [
    ("mastodon", mastodon, "\(mastodon)/statuses/1", ["https://files.example/1.jpg"]),
    ("misskey", misskey, "https://misskey.example/notes/9def", ["https://files.example/1.webp"]),
    ("akkoma", akkoma, "https://akkoma.example/objects/0f1e2d3c-0000-4000-8000-000000000001", ["https://files.example/1.jpg"]),
    ("gotosocial", goToSocial, "\(goToSocial)/statuses/01JGBXS0000000000000000001", ["https://files.example/1.jpg"]),
    ("pixelfed", pixelfed, "https://pixelfed.example/p/maya/700000000000000001", []),
    ("lemmy", lemmy, "https://lemmy.example/comment/1", []),
    ("peertube", peerTube, "https://peertube.example/videos/watch/0f1e2d3c-0000-4000-8000-0000000000aa/comments/1", []),
    ("wordpress", wordPress, "https://blog.example/?c=9", [])
  ]

  private static let activities: [Expected] = [
    Expected(server: "mastodon", name: "follow", type: .follow, actor: mastodon, object: .url(owner)),
    Expected(server: "mastodon", name: "like", type: .like, actor: mastodon, object: .url(post)),
    Expected(server: "mastodon", name: "announce", type: .announce, actor: mastodon, object: .url(post), isPublic: true),
    Expected(server: "mastodon", name: "delete", type: .delete, actor: mastodon, object: .tombstone("\(mastodon)/statuses/1"), isPublic: true),
    Expected(server: "mastodon", name: "delete-actor", type: .delete, actor: mastodon, object: .url(mastodon), isPublic: true),
    Expected(server: "mastodon", name: "undo", type: .undo, actor: mastodon, object: .object("https://mastodon.example/8a1f0c2e-5d5b-4a7e-9d5f-0b8c1f6f1a11", .follow)),

    Expected(server: "misskey", name: "follow", type: .follow, actor: misskey, object: .url(owner)),
    Expected(server: "misskey", name: "like", type: .like, actor: misskey, object: .url(post), content: ":blob:"),
    Expected(server: "misskey", name: "announce", type: .announce, actor: misskey, object: .url(post), isPublic: true),
    Expected(server: "misskey", name: "delete", type: .delete, actor: misskey, object: .tombstone("https://misskey.example/notes/9def")),
    Expected(server: "misskey", name: "undo", type: .undo, actor: misskey, object: .object("https://misskey.example/likes/9aaa", .like)),

    Expected(server: "akkoma", name: "follow", type: .follow, actor: akkoma, object: .url(owner)),
    Expected(server: "akkoma", name: "like", type: .like, actor: akkoma, object: .url(post), isPublic: true),
    Expected(server: "akkoma", name: "announce", type: .announce, actor: akkoma, object: .url(post), isPublic: true),
    Expected(server: "akkoma", name: "emoji-react", type: .emojiReact, actor: akkoma, object: .url(post), isPublic: true, content: "\u{1F525}"),
    Expected(server: "akkoma", name: "delete", type: .delete, actor: akkoma, object: .url("https://akkoma.example/objects/0f1e2d3c-0000-4000-8000-000000000001"), isPublic: true),
    Expected(server: "akkoma", name: "undo", type: .undo, actor: akkoma, object: .object("https://akkoma.example/activities/0f1e2d3c-0000-4000-8000-000000000004", .emojiReact), isPublic: true),

    Expected(server: "gotosocial", name: "follow", type: .follow, actor: goToSocial, object: .url(owner)),
    Expected(server: "gotosocial", name: "like", type: .like, actor: goToSocial, object: .url(post)),
    Expected(server: "gotosocial", name: "announce", type: .announce, actor: goToSocial, object: .url(post), isPublic: true),
    Expected(server: "gotosocial", name: "delete", type: .delete, actor: goToSocial, object: .url("\(goToSocial)/statuses/01JGBXS0000000000000000001"), isPublic: true),
    Expected(server: "gotosocial", name: "undo", type: .undo, actor: goToSocial, object: .object("\(goToSocial)/follow/01JGBXS0000000000000000002", .follow)),

    Expected(server: "pixelfed", name: "follow", type: .follow, actor: pixelfed, object: .url(owner)),
    Expected(server: "pixelfed", name: "like", type: .like, actor: pixelfed, object: .url(post)),
    Expected(server: "pixelfed", name: "announce", type: .announce, actor: pixelfed, object: .url(post), isPublic: true),
    Expected(server: "pixelfed", name: "delete", type: .delete, actor: pixelfed, object: .tombstone("https://pixelfed.example/p/maya/700000000000000001")),
    Expected(server: "pixelfed", name: "undo", type: .undo, actor: pixelfed, object: .object("\(pixelfed)#follow/14", .follow)),

    Expected(server: "lemmy", name: "follow", type: .follow, actor: lemmy, object: .url(owner)),
    Expected(server: "lemmy", name: "like", type: .like, actor: lemmy, object: .url(post)),
    // A community sends on the whole activity, not only what it is about
    Expected(server: "lemmy", name: "announce", type: .announce, actor: "https://lemmy.example/c/ceramics", object: .object("https://lemmy.example/activities/create/0f1e2d3c-0000-4000-8000-000000000002", .create), isPublic: true),
    Expected(server: "lemmy", name: "delete", type: .delete, actor: lemmy, object: .url("https://lemmy.example/comment/1"), isPublic: true),
    Expected(server: "lemmy", name: "undo", type: .undo, actor: lemmy, object: .object("https://lemmy.example/activities/like/0f1e2d3c-0000-4000-8000-000000000003", .like)),

    Expected(server: "peertube", name: "follow", type: .follow, actor: peerTube, object: .url(owner)),
    Expected(server: "peertube", name: "like", type: .like, actor: peerTube, object: .url(post), isPublic: true),
    Expected(server: "peertube", name: "announce", type: .announce, actor: "https://peertube.example/video-channels/kiln", object: .url("https://peertube.example/videos/watch/0f1e2d3c-0000-4000-8000-0000000000aa"), isPublic: true),
    Expected(server: "peertube", name: "delete", type: .delete, actor: peerTube, object: .url("https://peertube.example/videos/watch/0f1e2d3c-0000-4000-8000-0000000000aa/comments/1"), isPublic: true),
    Expected(server: "peertube", name: "undo", type: .undo, actor: peerTube, object: .object("\(peerTube)/follows/11", .follow)),
    // There is no model of a video, so its URL is what is left
    Expected(server: "peertube", name: "update", type: .update, actor: peerTube, object: .url("https://peertube.example/videos/watch/0f1e2d3c-0000-4000-8000-0000000000aa"), isPublic: true),

    Expected(server: "wordpress", name: "follow", type: .follow, actor: wordPress, object: .url(owner)),
    Expected(server: "wordpress", name: "like", type: .like, actor: wordPress, object: .url(post), isPublic: true),
    Expected(server: "wordpress", name: "announce", type: .announce, actor: "https://blog.example/?author=0", object: .url("https://blog.example/?p=3"), isPublic: true),
    Expected(server: "wordpress", name: "delete", type: .delete, actor: wordPress, object: .tombstone("https://blog.example/?c=9"), isPublic: true),
    Expected(server: "wordpress", name: "undo", type: .undo, actor: wordPress, object: .object("https://blog.example/wp-json/activitypub/1.0/actors/1/outbox#follow-1", .follow)),
    // Nor of an article
    Expected(server: "wordpress", name: "update", type: .update, actor: wordPress, object: .url("https://blog.example/?p=3"), isPublic: true)
  ]

  /// The servers whose `update` is an edited comment.
  private static let editsNotes = ["mastodon", "misskey", "akkoma", "gotosocial", "pixelfed", "lemmy"]

  func testEveryActor() throws {
    let expected: [(server: String, id: String, key: String, inbox: String?, sharedInbox: String, name: String, icon: String?, page: String)] = [
      ("mastodon", Self.mastodon, "#main-key", nil, "https://mastodon.example/inbox", "Maya :blob:", "https://files.example/maya.jpg", "https://mastodon.example/@maya"),
      ("misskey", Self.misskey, "#main-key", nil, "https://misskey.example/inbox", "", "https://misskey.example/avatar.webp", "https://misskey.example/@maya"),
      ("akkoma", Self.akkoma, "#main-key", nil, "https://akkoma.example/inbox", "Maya", "https://akkoma.example/media/maya.png", Self.akkoma),
      ("gotosocial", Self.goToSocial, "/main-key", nil, "https://gts.example/users/maya/inbox", "Maya", nil, "https://gts.example/@maya"),
      ("pixelfed", Self.pixelfed, "#main-key", nil, "https://pixelfed.example/f/inbox", "Maya", "https://pixelfed.example/storage/avatars/maya.jpg", "https://pixelfed.example/maya"),
      ("lemmy", Self.lemmy, "#main-key", nil, "https://lemmy.example/inbox", "", nil, Self.lemmy),
      ("peertube", Self.peerTube, "#main-key", nil, "https://peertube.example/inbox", "Maya", "https://peertube.example/lazy-static/avatars/s.png", Self.peerTube),
      ("wordpress", Self.wordPress, "#main-key", "https://blog.example/wp-json/activitypub/1.0/actors/1/inbox", "https://blog.example/wp-json/activitypub/1.0/inbox", "Maya", "https://files.example/maya.png", "https://blog.example/author/maya/")
    ]

    XCTAssertEqual(expected.map(\.server).sorted(), Fixture.servers)

    for actor in expected {
      let profile = try Fixture.decode(APMastodonProfile.self, actor.server, "actor")
      let inbox = actor.inbox ?? "\(actor.id)/inbox"
      XCTAssertEqual(profile.actorID, actor.id)
      XCTAssertEqual(profile.inboxURI, inbox)
      XCTAssertEqual(profile.sharedInboxURI, actor.sharedInbox)
      XCTAssertEqual(profile.avatarURI, actor.icon, actor.id)
      XCTAssertEqual(profile.preferredUsername, "maya", actor.id)
      XCTAssertEqual(profile.name, actor.name, actor.id)
      XCTAssertEqual(profile.url, actor.page, actor.id)
      XCTAssertEqual(profile.publicKey.id, "\(actor.id)\(actor.key)")
      XCTAssertEqual(profile.publicKey.owner, actor.id)
      XCTAssertTrue(profile.publicKey.publicKeyPem.hasPrefix("-----BEGIN PUBLIC KEY-----"), actor.id)
    }
  }

  /// The note by itself, as it is fetched, and in the activity that it arrives with.
  func testEveryNote() throws {
    XCTAssertEqual(Self.notes.map(\.server).sorted(), Fixture.servers)

    for expected in Self.notes {
      let create = try Fixture.decode(APActivity.self, expected.server, "create")
      XCTAssertEqual(create.type, .create, expected.server)
      XCTAssertEqual(create.actor.absoluteString, expected.actor)
      XCTAssertFalse(create.hasUnreadableAudience, expected.server)

      guard case .left(let embedded) = create.object else {
        XCTFail("\(expected.server): the note did not decode as an object")
        continue
      }

      for note in [try Fixture.decode(APActivity.Object.self, expected.server, "note"), embedded] {
        XCTAssertEqual(note.id, expected.id)
        XCTAssertEqual(note.type, .note, expected.id)
        XCTAssertEqual(note.attributedTo?.absoluteString, expected.actor, expected.id)
        XCTAssertEqual(note.inReplyTo, "https://incise.app/posts/42", expected.id)
        XCTAssertTrue(note.content?.contains("Lovely") == true, expected.id)
        XCTAssertEqual(note.published.map { Int($0.timeIntervalSince1970) }, 1_798_625_472, expected.id)
        XCTAssertEqual(note.attachment?.map(\.url.absoluteString) ?? [], expected.attachments, expected.id)
        XCTAssertEqual(note.tag?.filter { $0.type == "Mention" }.map(\.href.absoluteString), [Self.owner], expected.id)
        XCTAssertFalse(note.hasUnreadableAudience, expected.id)

        let audience = Set(((note.to ?? []) + (note.cc ?? [])).map(\.absoluteString))
        XCTAssertTrue(audience.contains(Self.everyone), expected.id)
      }
    }
  }

  func testEveryEditedNote() throws {
    for expected in Self.notes where Self.editsNotes.contains(expected.server) {
      let update = try Fixture.decode(APActivity.self, expected.server, "update")
      XCTAssertEqual(update.type, .update)

      guard case .left(let note) = update.object else {
        XCTFail("\(expected.server): the note did not decode as an object")
        continue
      }

      XCTAssertEqual(note.id, expected.id)
      XCTAssertTrue(note.content?.contains("glaze") == true, expected.id)
      XCTAssertEqual(note.updated.map { Int($0.timeIntervalSince1970) }, 1_798_625_532, expected.id)
    }
  }

  func testEveryOtherActivity() throws {
    for expected in Self.activities {
      let label = "\(expected.server)/\(expected.name)"
      let activity = try Fixture.decode(APActivity.self, expected.server, expected.name)
      XCTAssertEqual(activity.type, expected.type, label)
      XCTAssertEqual(activity.actor.absoluteString, expected.actor, label)
      XCTAssertEqual(Object(activity.object), expected.object, label)
      XCTAssertEqual(activity.content, expected.content, label)
      XCTAssertFalse(activity.id.isEmpty, label)
      XCTAssertFalse(activity.hasUnreadableAudience, label)

      let audience = ((activity.to ?? []) + (activity.cc ?? [])).map(\.absoluteString)
      XCTAssertEqual(audience.contains(Self.everyone), expected.isPublic, label)

      // An undo names what it takes back
      if expected.type == .undo, case .left(let undone) = activity.object {
        XCTAssertEqual(undone.actor?.absoluteString, expected.actor, label)
        XCTAssertEqual(undone.object?.absoluteString, undone.type == .follow ? Self.owner : Self.post, label)
      }

      // What is read before the signature is verified has to say the same
      let envelope = try APActivityEnvelope(body: Fixture.data(expected.server, expected.name))
      XCTAssertEqual(envelope.id, activity.id, label)
      XCTAssertEqual(envelope.type, expected.type.rawValue, label)
      XCTAssertEqual(envelope.actor, expected.actor, label)
      XCTAssertEqual(envelope.isActorDeletion, expected.name == "delete-actor", label)
    }
  }

  /// A file that no table names is not tested.
  func testNoFixtureIsLeftOut() throws {
    for server in Fixture.servers {
      let tested = ["actor", "note", "create"]
        + Self.activities.filter { $0.server == server }.map(\.name)
        + (Self.editsNotes.contains(server) ? ["update"] : [])

      XCTAssertEqual(try Fixture.names(of: server), tested.sorted(), server)
    }
  }
}
