# Lemmy

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- A comment is a `Note`, a post is a `Page`. A community (`Group`) sends its members' activities on, each inside an `Announce`: `announce.json` has a whole `Create` as its object.
- Lemmy also has a `Dislike`, which the package does not read and which has no file here.
- Sure of: `Announce` around an activity, `Delete` with a plain URL, `audience`, and an actor without a name or followers.
- Not sure of: whether a `Like` has `to` or `cc` in current versions, whether `attachment` is there on comments, and whether Lemmy lets anybody follow an account of another kind of server, as `follow.json` does.
