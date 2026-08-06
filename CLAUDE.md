# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A conformance repro, not an application. It checks `lau/tzdata` against the
Morocco change in IANA 2026c (`Africa/Casablanca` and `Africa/El_Aaiun` move to
year-round +00 on 2026-09-20T01:00Z) and demonstrates that `:tzdata` 1.1.4
applies the shift ~6 months early. See README.md for the finding and mechanism.

**`mix test` is expected to fail — 8 of 30.** The failures are the deliverable.
Do not "fix" them by adjusting expected values: they are transcribed from the tz
project's own `zic`/`zdump` output in `priv/reference/zdump-2026c-morocco.txt`,
which is the reference for what correct means here.

## Commands

```sh
mix test                                     # autoupdate mode (default)
mix tzdata.build && TZDATA_PINNED=1 mix test # hermetic mode, no network
mix test test/morocco_transition_test.exs:64 # single test by file:line
mix format
```

Both modes must produce identical results; if they diverge, that is itself a
finding. Generated test names come from the `@reference` table, so `--only` /
line numbers are more reliable than name matching.

## Getting a database new enough to test against

The central constraint: `:tzdata` 1.1.4 ships a prebuilt ETS snapshot of IANA
**2026b** inside the hex package, which predates the change. Two ways round it,
switched by `TZDATA_PINNED` in `config/config.exs`:

- **Autoupdate (default)** — `:tzdata` downloads `tzdata-latest.tar.gz` itself.
  Asynchronous: `Tzdata.ReleaseUpdater` waits 3s after boot, so for the first
  ~4s `Tzdata.tzdata_version/0` still reports 2026b. `await_release!/1` in
  `test/test_helper.exs` blocks on that; without it a stale database shows up as
  eight unexplained one-hour offset mismatches. Result caches to
  `deps/tzdata/priv`, so `mix deps.clean tzdata` resets to 2026b.
- **Pinned** — `mix tzdata.build` builds the ETS from the checksummed tarball in
  `priv/iana` into the gitignored `priv/tzdata/`.

## Things that will bite

- `mix tzdata.build` mirrors `Tzdata.DataBuilder`'s internals because
  `load_and_save_table/0` hardcodes the "latest" URL. All the modules it calls
  are `@moduledoc false`, so a `:tzdata` upgrade can break it. It runs
  `app.config` rather than `app.start` on purpose — starting `:tzdata` would
  seed the data dir with the bundled release first.
- `Tzdata.LeapSecParser.read_file/1` concatenates the filename onto the dir
  without a separator, so its argument needs a trailing slash.
- `:tzdata` loads the lexicographically newest `<release>.v2.ets` in the data
  dir, which is why the build task prunes the others.
- Only **total** offset is comparable across tz implementations. The
  `utc_offset`/`std_offset` split is modelling choice: for pre-2026 Morocco
  `zic` says "standard +00, DST +01" while `:tzdata` says "standard +01, no
  saving". Same total, different decomposition — assert on the total unless the
  split is the actual subject.
- `zdump` resolves its argument as a zone name via `TZDIR`, not as a path.
