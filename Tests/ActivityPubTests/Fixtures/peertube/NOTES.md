# PeerTube

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- A comment is a `Note`, a video is a `Video`. `update.json` is about a video, whose `attributedTo` lists an account and a channel. `announce.json` is a channel that shares its own video.
- Sure of: `icon` as a list of sizes, `url` of a video as a list of `Link`s.
- Not sure of: `replyApproval`, `mediaType` of a comment, the ids of `Delete` and `Undo`, and most of what a `Video` has. This one is a small part of it.
