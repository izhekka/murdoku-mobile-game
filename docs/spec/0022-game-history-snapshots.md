# 0022. Game history: whole-game snapshots, capped, in preferences

**Status:** accepted
**Date:** 2026-12-04

## Context
Statistics kept only totals, and a game that ended was deleted
(`clearActiveGame`). The owner wants players to look back at the games
they played: a list per difficulty and the map as it was when the game
ended or was left. The app's only storage is shared_preferences, which
holds every key in memory, and the runtime dependency set is fixed.

## Decision
Every game is archived when it ends — won, revealed, quit, or replaced by
a new or daily case — as one history entry: the whole game snapshot
(`SavedGame` payload: case plus final board), a finished flag, the UTC end
time, and a unique integer id. Entries live in shared_preferences under
one versioned key, per difficulty, capped at the latest 50; the oldest is
dropped on insert. The archive happens in `GameNotifier` at the five
endings, so no screen can bypass it. A replaced game is read from the
controller when it is playing, otherwise from the stored save (the app
was closed mid-game). History games are read-only: two pushed routes show
the per-difficulty list and a map-plus-suspects view, and they never
touch the game in progress. "Reset all progress" clears the history.

## Alternatives considered
- Store the seed and difficulty, regenerate on view — much smaller, but
  the generator changes often; after an update a stored seed yields a
  different map with the saved guests on wrong cells. Rejected.
- A database package — rejected by the fixed runtime dependency set.
- No cap — rejected: preferences are loaded into memory at launch and
  would grow forever.
- Timestamp as the id — rejected: tests pin the clock, so two games can
  share one.
- A third status for revealed games — rejected: the owner asked for
  finished and not finished.

## Consequences
- Storage grows by about 2–3.5 KB per game, at most about 420 KB.
- The history starts empty for existing players. Their totals do not
  change.
- A future change that bumps the history version clears it, the same
  rule as the case pool. Prefer optional fields with defaults.
- Board state added to the active save later (for example #131 notes)
  joins the archive without extra work if it lives in `BoardSnapshot`.
