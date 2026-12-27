# Fixed Cocktails in private lobbies

This changes one lobby's deck, not anyone's saved Cocktail settings, the
seed, stake or ruleset. Both clients need the private Cocktail feature and
the constituent decks, but their lists of Spotlight recipes can differ.

## Pick a Spotlight

1. Create a private Nemesis lobby. In **Lobby Options → Decks & Seed**, leave
   Deck Mode on **Select**. A guest can join before or after the pick.
2. Browse **Spotlight Cocktails**. Check the three decks in order and press
   **Use Cocktail**. Browsing alone doesn't publish anything.
3. Check the name on both deck buttons and the ingredients in the guest's
   Lobby Options. The guest must ready again. Start and rematch in the same
   lobby; both runs should apply the same three decks on both clients.
4. **Clear mix** returns to the current host's ordinary rolls. It keeps the
   selected back. Clear before switching to a different deck, Draft, Different
   Decks or a ruleset with a required back. If those conflict with the fixed
   choice, Start refuses rather than quietly rolling something else.

`PVP.spotlight_cocktails()` supplies the historical picks. Entries preserve
the announced order of the three backs. Where a separate title isn't known,
the creator's credit is the label. The original format and date are historical
data, not settings to apply. An edit publishes the name and keys, never a
position in the list.

## Developer check with a custom mix

In the **host game's Lua environment** (a developer console or a scenario's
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
The name is optional. The existing receiver rejects the entire mix and leaves
on incompatibility. At blind selection, verify on each client:

```lua
assert(table.concat(G.GAME.modifiers.mp_cocktail, ",") == "b_abandoned,b_blue,b_black")
```

Between games the host can replace the mix with another call or run
`assert(PVP.clear_private_cocktail())`.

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
