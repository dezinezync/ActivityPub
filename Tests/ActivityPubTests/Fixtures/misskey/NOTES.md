# Misskey and Sharkey

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- A reaction is a `Like` with `content` and `_misskey_reaction`, not an `EmojiReact`, so there is no `emoji-react.json`.
- Sure of: `null` where there is no name or summary, `sharedInbox` in two places, ids under `/notes` and `/users`.
- Not sure of: which activities have an `id` in which form (`Delete` most of all), and whether every version puts `tag` in a `Like`. Misskey does not edit notes, and Sharkey does. The `Update` of a note here is a guess at Sharkey's.
