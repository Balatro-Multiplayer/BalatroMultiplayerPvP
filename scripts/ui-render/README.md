# Headless PvP UI previews

On macOS, launch modded Balatro once to populate the Lovely dump. Use a
trusted installation: the renderer executes Lua from that dump, the game
and your checkouts. Refresh the dump after changing patches or mods.
Requires Bash and `timeout` (GNU coreutils).

From the PvP root, choose the scene that matches your checkout:

```sh
# Play with Friends navigation (feat/play-with-friends or a descendant)
MPAPI_DIR=/path/to/BalatroMultiplayerAPI ./scripts/render-ui play

# Spotlight picker (#712); also renders the gallery if present
PVP_DIR=/path/to/pvp-with-spotlight ./scripts/render-ui spotlight
```

`PVP_DIR` defaults to this repo and `MPAPI_DIR` to its sibling
`BalatroMultiplayerAPI`. Override `GAME` (Balatro.app/Contents) or `DUMP`
(Mods/lovely/dump) for nonstandard installs. `OUT` defaults to the ignored
`scripts/ui-render/out/`; `PX=70` gives 1400×805. Use a fresh `OUT` when
comparing versions: earlier files aren't cleared. Keep game art local.

The launcher copies only the LÖVE runtime into a temporary bundle and
disables the window, audio and graphics. `engine.lua` boots Balatro's
layout code with simulated game state. `compositor.lua` paints the layout
to PNG. Each scene module owns its stubs and calls `shoot(name, definition)`
with a real UI definition; the returned UIBox can be checked for expected
controls. Add new scene names to the launcher's case statement.

Missing font glyphs warn. Script errors, missing required controls in Play,
an off-screen first panel or a 60-second timeout fail the command. This is
not general overlap detection. English only; no shaders, animation, focus,
hover or live network state. Shadows and corners are approximate. Spotlight
stubs the header badges and only draws deck backs. Verify in-game before
relying on a preview for pixel fit or interaction.
