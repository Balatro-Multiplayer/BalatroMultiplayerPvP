# Vote to Cancel: handoff

Branch `claude/tender-ritchie-0q19vl` in BalatroMultiplayerServer, BalatroMultiplayerAPI and
BalatroMultiplayerPvP. No PRs are open. This is a working note: delete it before merging.

## What it does

Every player still in the match votes from the pause menu. Once all have voted within 30 seconds,
the match ends as `cancelled`: no MMR change, no win or loss, no placement game used.

- **Ranked:** until the first PvP blind resolves. Then the button locks: "Too late to cancel".
- **Casual and private:** any time.
- **Never** once a result is reported or pending, or the match is contested.
- A host can no longer abandon a matchmade game alone.

Decided on purpose:

- No weekly cap. One was built and then removed, so each branch has it going in and coming out.
  Squash when merging.
- A late bug in ranked is a draw, a forfeit, or played on. Contest stays for cheating and stalling,
  to keep the moderator queue short. Don't point players with bugs to it.
- Draws are still rated.

## Tested so far

The automated tests pass: all of Nakama, the MPAPI and PvP Lua tests, and the API server's mirror
and service-queue tests. **Nobody has run it in the real game.** The button, chat lines and end
screen have never been seen on a screen.

## Testing checklist

Needs two clients on the branch builds of PvP and MPAPI, and a server on the branch.
`scripts/run_pair.sh` starts two clients on macOS (`tests/scenarios/pair.md`). It has no cancel
scenario yet; `pair_pvp_blind.lua` is the closest one to copy.

### Ranked, before the first PvP blind

- [ ] "Vote to Cancel" is in the pause menu, and its text fits the button.
- [ ] One vote: both players see "NAME votes to cancel the match: 1/2" in chat.
- [ ] The same player votes again within 30 seconds: only they see "You already voted to cancel."
- [ ] Nobody answers for 30 seconds: both see "The cancel vote expired."
- [ ] The other player votes after that: it counts as 1/2, not 2/2.
- [ ] Both vote in time: both get the MATCH CANCELLED screen, and its text fits.
- [ ] Neither player's rating, wins, losses or placement count changed.
- [ ] Repeat with the guest voting first.
- [ ] Repeat while one player is mid-hand, in the shop, and in a booster pack. Nobody gets stuck.
- [ ] One player leaves the cancelled screen first: the other's screen does not turn into a win.
- [ ] Both can queue again straight away.

### Ranked, after the first PvP blind

- [ ] The button is grey and says "Too late to cancel", for host and guest.
- [ ] Pause menu already open when the blind resolves, then vote: refused with "Too late to cancel
      this match."
- [ ] A vote from just before the blind resolves can't be completed after it.
- [ ] Disconnect and rejoin: the button is still locked.
- [ ] The draw vote still works, and still changes MMR.

### Casual and private

- [ ] Casual: cancel works after a PvP blind.
- [ ] Private: cancel works, and Return to Lobby works from the cancelled screen.
- [ ] Three players: two votes do nothing, the third cancels.
- [ ] Three players, one eliminated but still in the lobby: known limit, their vote is still needed.
- [ ] Practice mode: no cancel button.

### Refusals

- [ ] Opponent is waiting on a pending death: "This match cannot be cancelled right now."
- [ ] Opponent disconnected: one vote does not cancel.
- [ ] Opponent left for good: the player who stayed gets the win, not a cancel.

### History

- [ ] In-game match history, the replay list and the website's matches page say "Cancelled".

### Old versions

- [ ] New mod on an old server: no cancel button, everything else works.
- [ ] New PvP on an old MPAPI: no cancel button, no crash when joining a lobby.

## Release order

1. API server and website
2. Nakama
3. MPAPI
4. PvP

If Nakama goes before the API server, cancelled games are stored as `completed`.

## Known hole, not fixed

A modified host can restart a ranked match alone, at any point, even while losing.
`mpapi_restart_game` trusts the host that everyone voted for a new seed. It was there before this
work, and is now the main way around the cutoff. Fix it next (see 1 below).

## Gut feelings about the code around it

Opinions from building this, not a plan. Nothing here has been started.

### 1. "Everyone agrees" is rebuilt for every vote

Seed and draw votes are counted on each client, and the host then announces the outcome. Cancel is
counted on the server. One server-side vote could do all three: a kind, the votes and an expiry,
with the kind deciding what happens once everyone agrees. It should delete code, and it closes the
hole above, because the server would know whether anyone voted.

Look at: `pvp_api/run_actions.lua`; server `nakama/src/actions/cancel.ts`, `registry.ts`.

**If only one gets fixed, fix this one.** It is the smallest, and it fixes a real exploit.

### 2. The server learns about the match by eavesdropping

The referee runs in the host's game. To learn that a PvP blind resolved, the server reads the host's
relayed messages and recognises two shapes: `pvp_end_pvp` or `pvp_win` on their own, or an `outcome`
inside `pvp_round_state`. Rename one in the mod and the cutoff silently stops working.

Small fix: an explicit "PvP blind resolved" message. Big fix: a referee on the server, which is also
where most of the trust-the-host problems point.

Look at: `pvp_api/referee.lua` (`broadcast`); server `cancel.ts` (`resolvesPvpBlind`).

### 3. Nobody owns "how did this match end?"

The mod spreads it over `won`, `draw`, `contested`, `cancelled`, `eliminated`, `result_handled` and
`pending_death_screen` on `PVP.GAME`: 48 mentions in 11 files. The server has one status, but "does
this status have a result?" is a hand-written list in several places. One `outcome` value in the mod
and one table on the server would cover it.

This work made it a bit worse. The cancelled screen is the draw screen with another title, so the
client's own replay log records a cancelled match as `"draw"`. Contested matches already did that.

Look at: `networking/action_handlers.lua` (`action_draw_game`), `ui/cancel_match.lua`,
`ui/game/game_end.lua`; server `results.ts`, `anticheat.ts`, `match_edit.ts`.
