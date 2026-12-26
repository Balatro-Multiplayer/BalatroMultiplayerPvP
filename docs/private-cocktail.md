# Fixed Cocktails in private lobbies

Use the **same development build on both clients**. This changes one lobby's
deck, not anyone's saved Cocktail settings, the seed, stake or ruleset.

1. Create a private Head-to-Head lobby. Leave Deck Mode on **Select** and use
   Expanded. Wait for the lobby to connect. The guest can join before or after
   the edit.
2. In the **host game's Lua environment** (a developer console or a scenario's
   `run` callback, not a standalone Lua shell), run:

   ```lua
   assert(PVP.set_private_cocktail({
       name = "Black Velvet",
       decks = { "b_abandoned", "b_blue", "b_black" },
   }))
   ```

   This selects the Cocktail back too. The call returns `true` when submitted,
   or `false, reason` without publishing on invalid input. Use one to three
   distinct keys from `PVP.get_cocktail_decks()`, **in application order**.
   The name is optional. Every client must have the backs installed; the
   existing receiver rejects the entire mix and leaves on incompatibility.
3. Wait for **Black Velvet** on both deck buttons. An edit resets Ready; the
   guest must ready again. Start, then rematch in the same lobby. On each
   client at blind selection, verify:

   ```lua
   assert(table.concat(G.GAME.modifiers.mp_cocktail, ",") == "b_abandoned,b_blue,b_black")
   ```

4. Between games the current host can replace the mix with another call, or run
   `assert(PVP.clear_private_cocktail())`. Clearing keeps the selected back but
   returns to rolling the current host's preferences at each start. Clear before
   switching to another deck, Draft, Different Decks or a ruleset that requires
   its own back; a conflicting fixed start is refused, not silently rerolled.

## What survives

The host sends `deck`, `cocktail_recipe = {name, decks}` and
`private_cocktail = {fixed, revision}` in one metadata patch. Clear writes
`cocktail_recipe = false` and a new revision with `fixed = false`. Other lobby
patches merge without overwriting these keys. A promoted guest uses this
policy, **not** the presence of a recipe: ordinary rolls leave a recipe too.

The revision only identifies edits within the lobby. Nakama doesn't reset
Ready on metadata writes. PvP waits for the edit echo and an Unready from
each existing guest, using the normal server Ready action. This is a client
guard, not server enforcement or a versioned Ready protocol. A missed echo
or Unready can stall the edit; recreate the lobby if necessary.

- **Save/import:** No persistent preset or versioned file format. An importer
  would need to validate content, mode and settings before applying anything.
- **Reconnect:** A live lobby snapshot carries the mix. Recovery of in-flight
  edits and readiness isn't guaranteed. Crash catch-up can build the run from
  a log before the live lobby is attached.
- **Replay:** The run log records the back, not the ordered mix. Record the
  resolved mix per run and restore it before deck application in replay and
  crash catch-up; `PVP.cocktail_recipe()` currently requires a lobby code.

Headless two-client check from the PvP root:
`MPAPI_DIR=/path/to/BalatroMultiplayerAPI luajit tests/unit/private_cocktail_test.lua`.
