# crash/rejoin pair run

two real clients play a Nemesis match; one is killed with SIGKILL at a chosen point
(a real crash: no cleanup, the OS just closes its socket), relaunched as the same
account, clicks Reconnect, and both play on through a second PvP blind.

```sh
bash scripts/run_crash_pair.sh                                  # guest crashes mid PvP blind
BMP_CRASH_AT=pvp_scoring bash scripts/run_crash_pair.sh         # during the hand's scoring
BMP_CRASH_AT=shop BMP_CRASH_ROLE=host bash scripts/run_crash_pair.sh
```

| `BMP_CRASH_AT` | where the victim dies |
|---|---|
| `blind_select` | ante 1 blind select, before any action |
| `pvp_mid` (default) | PvP blind, after one scored hand, back at hand selection |
| `pvp_scoring` | PvP blind, while the first hand is scoring |
| `shop` | after the PvP blind, in the shop |

`BMP_CRASH_ROLE` is `guest` (default) or `host` (the referee). `BMP_CRASH_DOWNTIME`
is how long the game stays dead (default 5 s; the local server holds the seat 120 s).

## what you get

a run dir under `crash_runs/` in the workspace (not `/tmp`, so it survives), with:

- `report.md`: every PASS/FAIL line per client (host, crashed guest, relaunched guest).
- `*.lovely.log` copies of all three game logs (host, crashed guest, relaunched
  guest), `nakama.log`, screenshots (`before_crash`, `reconnect_prompt`,
  `rejoin_live`, `after_pvp_1`, `after_pvp_2`).


## how it records

`lib/crash_probe.lua` logs a `BMP_PROBE` line whenever a client's visible state
changes (stage, state, ante, hands, lives both ways, lobby, catching-up, page,
focused mod, whether the main-menu account panel or an overlay is on screen) and
one per lobby/connection event. it only reads.

## limits

- only real actions before the crash (skips, ready, plays). `pvp_start_round = 1`
  makes the ante 1 boss the PvP blind. a fixture like `P.jump_to_pvp` isn't in the
  server's run log, so the rejoin's replay would differ for the test's own reasons.
- both clients share one Balatro profile dir (same as `pair.md`).
- SIGKILL closes the socket at once; a network drop or power loss would leave it
  half-open. the server then sees the disconnect later.
- other mods in the Mods folder load in both clients.
