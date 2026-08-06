# tzdata_morocco_test

A minimum viable example checking [`lau/tzdata`](https://github.com/lau/tzdata)
against the Morocco change in IANA tzdata **2026c**:

> Morocco shifts from +01/+00 with negative Ramadan transitions to year-round +00
> on 2026-09-20 at 02:00.

**Result: `:tzdata` 1.1.4 does not conform.** It applies the shift roughly six
months early, so `Africa/Casablanca` and `Africa/El_Aaiun` report **+00 instead
of +01 for every instant between 2026-03-22T02:00Z and 2026-09-20T01:00Z**.

## Running it

```sh
mix deps.get
mix test
```

8 of 30 tests fail. Those failures are the reproduction.

## What the correct timeline is

IANA 2026c ends the `Morocco` rule list at 2026 and closes the `1:00 Morocco`
zone line on 2026 Sep 20 02:00 local, replacing it with a plain `0:00 -`:

```
Rule  Morocco  2026  only  -  Feb  15  3:00  -1:00  -
Rule  Morocco  2026  only  -  Mar  22  2:00   0     -

Zone Africa/Casablanca  ...
             0:00  Morocco  %z  2018 Oct 28  3:00
             1:00  Morocco  %z  2026 Sep 20  2:00
             0:00  -        %z
```

| UTC instant | offset | |
|---|---|---|
| 2026-02-15T02:00Z | +01 → **+00** | Ramadan 2026 begins (negative DST) |
| 2026-03-22T02:00Z | +00 → **+01** | Ramadan 2026 ends |
| 2026-09-20T01:00Z | +01 → **+00** | the permanent shift; +00 from here on |

The zone line's `UNTIL` of `2026 Sep 20 2:00` is unsuffixed, so it is wall clock
in the then-current +01 — hence 01:00Z, not 02:00Z.

Expected values in the suite are transcribed from the tz project's own tools, not
from `:tzdata`. See [`priv/reference/zdump-2026c-morocco.txt`](priv/reference/zdump-2026c-morocco.txt),
which was produced with `zic` + `zdump` and includes the commands to regenerate it.

## What `:tzdata` does instead

It skips the third row above and merges it into the second: the switch to +00
happens at **2026-03-22T02:00Z**, the moment Ramadan 2026 ends, and never
reverts. Both zones are affected identically. Everything after
2026-09-20T01:00Z is correct — the steady state is right, the path into it is
not. Two consequences:

- Any instant in the ~6 month window is off by one hour.
- The local hour `2026-09-20 01:00`–`01:59` should be *ambiguous* (clocks go
  back). `:tzdata` resolves it to a single instant, because in its timeline
  there is no transition there at all.

### Mechanism

In `Tzdata.PeriodBuilder`, the years to scan for rules are capped at the year of
the zone line's `UNTIL` (`period_builder.ex:69`), which for this line is 2026 —
the same year the `Morocco` rules run out. Processing the final 2026 rule then
satisfies both halves of this condition at `period_builder.ex:316`:

```elixir
no_more_rules = rules_tail == []
no_more_years = tl(years) == []

if last_included_rule || no_more_years && no_more_rules do
  h_calc_next_zone_line(btz_data, period, until_utc, zone_line_tl, letter)
```

so it advances to the next zone line at the last *rule* transition
(2026-03-22) rather than at the zone line's own `UNTIL` (2026-09-20),
discarding the tail of the line. The clause that handles exhausted rules
correctly — emitting a final period at the last rule's `save` up to the zone
line's `UNTIL` — is `calc_rule_periods/8` at `period_builder.ex:186`, and this
shortcut bypasses it.

The trigger is a zone line whose `UNTIL` falls in the same year as, and later
than, the last rule in its rule set. That is not Morocco-specific; it is just
where it currently bites.

## Getting a database that contains the change

`:tzdata` 1.1.4 ships a prebuilt snapshot of IANA **2026b** inside the hex
package, which predates the change, so the release has to come from elsewhere.
There are two modes, selected in `config/config.exs`.

### Autoupdate (default)

`mix test` lets `:tzdata` fetch `tzdata-latest.tar.gz` from IANA itself. Simple,
and it is what most applications actually run. Two caveats:

- **It is asynchronous.** `Tzdata.ReleaseUpdater` waits 3s after boot before
  polling, so for the first ~4s `Tzdata.tzdata_version/0` still reports the
  bundled 2026b. `TzdataMoroccoTest.await_release!/1` in `test/test_helper.exs`
  blocks until the swap lands, then the run is instant on subsequent invocations
  because the result is cached in `deps/tzdata/priv`.
- **It tracks "latest", not a version.** Needs network on first run, and offline
  it silently stays on 2026b. The `await_release!/1` guard turns that into one
  actionable error instead of eight offset mismatches.

### Pinned

```sh
mix tzdata.build          # build priv/tzdata/release_ets from priv/iana
TZDATA_PINNED=1 mix test
```

Hermetic: no network, and the release is fixed by this repo rather than by
whichever `:tzdata` version is installed. `mix tzdata.build` builds `:tzdata`'s
ETS snapshot from the checksummed IANA tarball vendored in `priv/iana`.
Both modes produce identical results.

`mix tzdata.build` exists because `Tzdata.DataBuilder.load_and_save_table/0`
hardcodes the "latest" download URL and so cannot be pointed at a specific
release; the task mirrors it against a local tarball. To pin a different
release, drop the tarball in `priv/iana` and update `@release` / `@sha256`.

## Versions

Findings above are against `:tzdata` 1.1.4 / IANA 2026c / Elixir 1.20.2 / OTP 29.
