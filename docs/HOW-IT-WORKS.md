# How it works

Notes on the design, and on the things that turned out to be harder than they
looked. Useful if you want to port this approach to another Godot game.

## The pipeline

The game ships as a Godot 4.7 PCK containing compiled GDScript (`.gdc`). The
build script:

1. Decompiles your copy with GDRE Tools into `build/recovered/`
2. Applies textual patches to a handful of the recovered scripts
3. Compiles the patched scripts, plus the mod's own scripts, back to bytecode
4. Writes a patched PCK and assembles a standalone modded copy

The bytecode revision is **101**, which GDRE labels `4.5.0`. Godot 4.7.1 loads
it. That single fact is what makes the whole approach viable.

Every patch site asserts an exact match count. A game update that moves those
lines fails the build loudly rather than silently producing a broken mod.

## Bootstrapping without an autoload

Registering a new autoload means binary-patching `project.binary`. Instead the
mod appends a `_ready()` to `impact_audio.gd`, an existing autoload small enough
to patch safely, which instantiates the manager into the scene root. No project
settings are touched.

## Per-player input

This is the part that makes player two a real player.

The game asks the global `Input` singleton whether an action is held. That is a
process-wide answer, so it cannot serve two players. Earlier attempts worked
around this by mutating the global `InputMap`, which necessarily breaks one
player to serve the other.

Instead each player gets a **router** that evaluates the game's own `InputMap`
actions against one specific device:

- Keyboard/mouse players evaluate key and mouse events
- Pad players evaluate joypad buttons and axes against **their** device id,
  ignoring the device recorded on the `InputMap` template (normally `-1`)

Because the router reads the live `InputMap`, player one keeps every keybind
they set in the options menu.

State is latched once per physics frame so `just_pressed` stays stable for all
readers within that frame, guarded by a frame counter so extra defensive calls
cost nothing.

Event-driven code paths (`_input`, `_unhandled_input`) are gated by device
ownership instead, using the real device id that runtime events carry.

Patched scripts call `_ss_p()` / `_ss_jp()` / `_ss_jr()`, which fall back to the
global singleton when no router is attached. Single-player behaviour is
therefore unchanged.

## Player two

Player two is a `duplicate()` of the real in-world player node, **not** an
instance of `player_controller.tscn` — that scene lacks several children the
world's player has (audio players in particular), so a script expecting them
gets nulls.

Two traps:

- The clone's `_ready()` would re-run save loading, `ResourceWarmer.warm_up()`
  and `GameState.start_game()`. A flag set **before** `add_child` makes it take
  a reduced path instead.
- `fail_safe.gd` respawns anything in the `player` group entering its volume,
  and bills the player for it. The clone stays out of that group until it has
  been placed, and spawns exactly on player one rather than beside them —
  offset spawns drop through the floor hole near the level's spawn point.

Players do not collide with each other (the player layer is absent from the
player collision mask), so sharing a spawn point is harmless.

## Rendering

Two `SubViewport`s share the root viewport's `World3D`. The real cameras stop
being `current`; each drives a mirror camera inside one half, copied from
`get_global_transform_interpolated()` so the view matches the interpolated
world.

Mutual visibility uses cull masks: player two's meshes move to their own visual
layer, then each camera's mask excludes its own body and includes the other's.

**The halves are positioned by hand, not by a container.** A container re-sort
reassigns sizes down to the `SubViewport`s, and resizing a viewport reallocates
its render target. Both halves are given identical sizes so swapping only
changes positions.

## Two bugs worth knowing about

Both cost real time, and both are the kind of thing that generalises.

**Global UI flags.** `InputManager` picks keyboard vs. gamepad button glyphs
from one global "last device used" flag. With two players that flag is wrong for
somebody: one player picking up a pad silently switched the *other* player's
on-screen prompts to gamepad glyphs, so a keyboard player was told to press a
button that did nothing. Prompts are now resolved per player.

**Hotkey collisions.** The swap was originally on `F9`, which the game binds to
quick-load. Every swap also triggered a full save reload mid-swap, which froze
and crashed the game — a fault that looked exactly like a rendering bug and was
misdiagnosed twice as one. Check the host game's keybind table before claiming a
hotkey.

## Testing

`python build.py --dev-test` includes a harness that boots straight into the
level and writes a report to `user://ss_diag.log`. It exists because the split
only activates once a level loads, which is otherwise several minutes of menu
clicking per iteration.

It verifies player spawning and placement, router attachment, viewport and cull
mask setup, HUD wiring, per-player label resolution, craft-timer routing and the
side swap.

**A headless run uses a dummy renderer.** It cannot allocate real render targets
and cannot reproduce GPU-related faults. Anything touching viewport sizing or
the graphics device has to be tested on a real display.
