# WordPress (the ActivityPub plugin)

Everything in this folder is a **hand-written approximation, not a captured payload**. It was written from knowledge of the format on 2026-12-30 and never compared with a running server. See `../README.md`.

- A post is a `Note` or an `Article`, by a setting. `update.json` is about an article, and `announce.json` is the blog's own actor (`?author=0`) that shares an author's post.
- Sure of: ids with a query (`?author=1`, `?p=3`) and an inbox under `/wp-json/`, which has nothing in common with the actor's own URL.
- Not sure of: the version these are of. The plugin changed its ids and its REST paths more than once. The fragments in the ids of activities, the path of `Follow`, whether it sends a `Like`, and `formerType` are guesses.
