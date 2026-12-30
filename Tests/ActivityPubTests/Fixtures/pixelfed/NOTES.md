# Pixelfed

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- Sure of: dates with `+00:00`, `tag` as one object when there is one, and `capabilities`.
- Not sure of: the ids of `Follow`, `Like` and their `Undo`, whether a `Delete` has an audience, and whether an edited comment is sent as an `Update` in this form.
