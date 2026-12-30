# Mastodon

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- `delete-actor.json` is what Mastodon sends when an account is deleted.
- Sure of: the shape of every activity here, `replies` embedded with an empty first page, and the linked data `signature`.
- Not sure of: the exact terms in `@context`, which change between versions, and the fragments in the ids of `Update` and `Undo`.
