# Fixed Cocktails in private lobbies

This changes one lobby's deck, not anyone's saved Cocktail settings, the
seed, stake or ruleset. Both clients need the private Cocktail feature and
the constituent decks, but their lists of Spotlight recipes can differ.

## Pick a Spotlight

1. Create a private Nemesis lobby. In **Lobby Options → Decks & Seed**, set
   Deck Mode to **Spotlight**. The latest Cocktail is picked and drawn under the
   row. A guest can join before or after.
2. **Change Cocktail** opens the gallery. Hover a deck for its description; press
   a tile to pick it.
3. Check the name on both deck buttons and the same three decks in the guest's
   Lobby Options. The guest must ready again. Start and rematch in the same
   lobby; both runs should apply the same three decks on both clients.
4. The deck button still opens the run setup screen. Picking the Cocktail Deck
   there changes the stake and keeps the mix. Picking another deck returns Deck
   Mode to Select.
5. Any other Deck Mode, or a ruleset with its own deck, ends the mix and gives
   back the deck it replaced. Returning to Spotlight finds the same Cocktail.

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

This sets Deck Mode to Spotlight and the Cocktail back too. The call returns `true` when submitted,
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

Deck Mode decides whether the mix is fixed, and both go out in one metadata
patch: the settings (`deck_mode = "spotlight"`), `deck`,
`cocktail_recipe = {name, decks}` and
`private_cocktail = {fixed, revision, mix, back}`. Leaving Spotlight writes
`cocktail_recipe = false` and a new revision with `fixed = false`; it keeps
`mix` for a return and restores `back`. Other lobby patches merge without
overwriting these keys. A promoted guest uses this policy, **not** the presence
of a recipe: ordinary rolls leave a recipe too.

The revision only identifies edits within the lobby. Nakama doesn't reset
Ready on metadata writes. PvP waits for the edit echo and an Unready from
each existing guest, using the normal server Ready action. A newer edit replaces
one still waiting. This is a client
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

A change of private game mode resets everyone's Ready on the server itself, so it
also settles an edit still waiting for an Unready. The Cocktail doesn't use that
reset: it marks a new mode, and clients drop their Teams picks with it.

Headless two-client check from the PvP root:
`MPAPI_DIR=/path/to/BalatroMultiplayerAPI luajit tests/unit/private_cocktail_test.lua`.
