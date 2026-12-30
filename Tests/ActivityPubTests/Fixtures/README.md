# Fixtures

Documents in the shape that other servers send them: one folder for each server software, one file for each kind of document.

**These are hand-written approximations. None of them was captured from a server.** They were written from knowledge of each format on 2026-12-30, without a network, and nobody compared them with real traffic. They show that the package reads the shapes it is meant to read. They do not show what a server sends today, so do not settle a question about one with them: look at its source or its real documents.

`NOTES.md` in each folder says what is certain about that server's files and what is not.

| Folder | Software |
| --- | --- |
| `mastodon` | Mastodon |
| `misskey` | Misskey, Sharkey |
| `akkoma` | Pleroma, Akkoma |
| `gotosocial` | GoToSocial |
| `pixelfed` | Pixelfed |
| `lemmy` | Lemmy |
| `peertube` | PeerTube |
| `wordpress` | WordPress with the ActivityPub plugin |

Each folder has `actor`, `note`, `create`, `follow`, `like`, `announce`, `delete`, `undo` and `update`. Only `akkoma` has `emoji-react`, because the others do not send that type. `mastodon` has `delete-actor` too.

The people and servers are made up, on `.example` hosts. The keys are not keys.

`FixtureTests` decodes every file, and fails when one is missing from its table. When you have a real payload, replace the file with it, take out what is private, and say in `NOTES.md` which software and version it is from.
