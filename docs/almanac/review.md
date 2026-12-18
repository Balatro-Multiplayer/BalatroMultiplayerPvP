# almanac-v1: reading guide

See [how to play](v1.md) and the [release checklist](release-checklist.md).

## What switches each draft on

- **Stake draft → ruleset.** The [private lobby header](../../ui/lobby/options/actions.lua) selects `ruleset_mp_almanac`. Deck Mode displays **Fixed** but stays `select` internally. [Run setup](../../pvp_api/actions/run_lifecycle.lua) requests the stake draft independently. The host proposes five stakes; the server runs the bans and pick. On completion the client forces `b_mp_almanac` and clears sleeves and challenges.
- **Deck drafts → actual deck.** [Applying the back](../../objects/decks/03_almanac.lua) creates `G.GAME.almanac_draft`. At each milestone the [shop/blind-select gate](../../overrides/almanac_draft.lua) rolls locally without a lobby code (including Practice). With a code, it waits for the server's offer and confirmation. There is no local fallback. Cocktail and random loadouts exclude this back.
- **Boss rules → two-player server lobby.** [The client](../../lib/almanac/shared_rules.lua) requires a server referee and `shared_pvp_rules = 2`, then accepts the Almanac ruleset or a private `shared_pvp_rules = true` flag. The [metadata writer](../../pvp_api/flow.lua) takes the flag from the ruleset. There's no standalone toggle in Lobby Options.

**Why restrict the deck online?** One player's deck choice can't set up a two-player draft. Outside the Almanac ruleset the server won't recognize the internal deck name `b_mp_almanac`, leaving the client waiting at ante 2. The [picker](../../overrides/hide_content.lua) hides the deck, [selection](../../overrides/run_start.lua) rejects it, and [switching rulesets](../../lib/lobby_settings.lua) resets leftover Almanac picks to Red Deck.

**Dependencies.** MultiplayerAPI 1.0.9 merges `lobby_settings` by setting name, preserving Almanac's `deck_mode` lock. Older versions treated the table as a list and dropped the lock. Separately, the API copies the server's `serverFeatures` into `lobby.server_features`. The server must advertise `almanac_draft = 1` and `shared_pvp_rules = 2`. Its `nakama/src/lobby/almanac.ts` and `shared_rules.ts` own online offers, acquisition histories, deadlines, timeout rolls and resolution.

## Reading order

1. **Entry.** `rulesets/zz_almanac.lua` appends `layers/almanac.lua` to Expanded's `_layer_order`. For this ruleset, `PVP.pvp_start_match` (`pvp_api/flow.lua`) checks for two players, Nemesis, both server features and a stake catalogue and cap that allow every variant.
2. **Stake draft.** `lib/draft.lua` (`almanac_board`, `almanac_tile_order`) is switched on in `pvp_api/actions/run_lifecycle.lua`. The stakes are in `objects/stakes/` (`00_planet`, `01_spectral`, `02_spectralplus`, `zz_white_minus`) and White-'s vouchers are in `overrides/white_minus.lua`.
3. **Deck draft.** `lib/almanac/draft.lua`. `D.definitions` hand-codes each deck because `Back:apply_to_run` only works at setup. `D.commit` records a pick before applying it, `state.busy` holds `save_run` until the pick has applied, and Orange's Giga pack has its own `pack_due` → `pack_active` checkpoint. Online polling is in `pvp_api/actions/almanac.lua` and the shop/blind-select gate is in `overrides/almanac_draft.lua`.
4. **Shared rules.** `lib/almanac/shared_rules.lua` defines the rules as Blind-shaped hooks and `shared_rules_round.lua` defines `R.Round` (`resolved` → `active` → `finished`). Dispatch is in `overrides/shared_pvp_rules.lua`. `pvp_api/referee.lua` `start_blind_2p` sends `pvp_rules_open` in place of `pvp_start_blind` from ante 3.
5. **Recovery.** `pvp_api/lobby_bridge.lua` calls `SHARED_RULES.sync()`. `lib/almanac/draft_replay.lua` and `shared_rules_replay.lua` replay the POV player's picks.
6. **UI.** `ui/almanac_draft.lua` (offer), `ui/almanac_backs.lua` (cosmetic back fan), `ui/almanac_forecast.lua` (pause menu), `ui/game/timer.lua` (pauses during drafts), `ui/main_menu/find_game.lua` (Coming Soon preview, no queue).

## Where to push

- **Catalogue copies.** Deck and rule antes exist in both the client (`D.definitions`, `R.definitions`) and the server (`DECK_ANTES`, `RULE_ANTES`). Only `tests/test_almanac_contract.lua` keeps them aligned.
- **Hand-coded decks.** Abandoned, Erratic and Checkered destroy or rewrite cards. Anaglyph, Heidelberg and Echo run every round through `D.calculate`. These need a check against the real deck config.
- **Detection.** Server `isAlmanac` and client `R.enabled` trust lobby metadata the host can edit. Move this to `rankedMode` before a queue exists.
- **Soft lock.** If the server never answers, the draft gate leaves the run on the "waiting" overlay.

## Running it

- **Offline:** run `lua` and `luajit` on `tests/test_almanac_*.lua` and `tests/test_shared_rules.lua`. The contract test needs `SERVER_DIR`; the setup test needs `MPAPI_DIR` with a trailing slash. Also `luajit tests/unit/draft_board_test.lua` and `ready_check_referee_test.lua`.
- **Server:** `corepack pnpm --dir nakama typecheck`, then `test`, then `build`.
- **Live:** `bash scripts/run_pair.sh pair_almanac` runs two real clients through the lobby, the stake draft, the ante-2 and ante-3 deck drafts, the rule reveal and two PvP blinds. `pair_almanac_stakes` takes `BMP_STAKE_VARIANT=planet|spectral|neither`. See `tests/scenarios/pair.md`.
- **Not covered live:** reconnect, replay, host migration, rule timeouts, matching picks, rule effects in play, antes 5 and 7, rematch and rendered layout. The product gate in `release-checklist.md` stays open until these are covered.

**Out of scope:** the queue (`pvp_ranked_almanac` exists, but nothing feeds it), baseline enforcement, rejecting Almanac in other queues, and ante scaling.
