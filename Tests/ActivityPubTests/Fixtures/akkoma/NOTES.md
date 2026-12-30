# Pleroma and Akkoma

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- Sure of: `EmojiReact` with `content`, `Delete` with a plain URL as its object, and an attachment whose `url` is a list of `Link`s.
- Not sure of: the `state` of a `Follow` on the wire, whether `formerRepresentations` is sent like this, and which optional fields are `null`, empty or missing.
