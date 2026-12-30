# GoToSocial

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- Sure of: one value where others send a list (`to`, `tag`, `attachment`), the key at `/main-key`, and `Delete` with a plain URL.
- Not sure of: the shape of `interactionPolicy`, which is still changing, the ids of `Undo` and `Update`, and whether the actor has a `sharedInbox` at all. The one here is the account's own inbox.
