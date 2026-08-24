# Project P.I.T.T — Local Split-Screen Co-op

![Two-player split-screen in Project P.I.T.T](docs/splitscreen.png)

Two-player local split-screen for [Project P.I.T.T](https://store.steampowered.com/app/4026250/).
Both halves run the game's real player code, so player two is a full
participant — not a camera on a stick.

## Install

1. Download **`ProjectPITT-SplitScreen-v1.0.0.zip`** from the
   [Releases page](https://github.com/SeedOfAnarky/projectpitt-splitscreen/releases)
2. Extract it **into your Project P.I.T.T folder**, so that
   `INSTALL-SPLITSCREEN.bat` sits next to `projectpitt.exe`
3. Double-click **`INSTALL-SPLITSCREEN.bat`**
4. Start the game normally — the screen splits when the level loads

Finding the game folder: in Steam, right-click **Project P.I.T.T** →
*Manage* → *Browse local files*.

The first install downloads a build tool (~42 MB) and takes a couple of
minutes. Your original game data is backed up first, and
**`UNINSTALL-SPLITSCREEN.bat`** puts everything back exactly as it was.

`F8` toggles split-screen · `F10` swaps sides · plug controllers in before
starting a game.

> **You need to own the game.** This repository and its releases contain no
> game content. The mod is built on your machine from the files you already
> have, and nothing belonging to the developer is redistributed.

---

## What you get

- Two players, split down the middle, sharing one world
- Player two is a clone of the game's own player, so it keeps the entire
  moveset: sprinting, crouching, sliding, the torch, grabbing and throwing,
  the rotate/snap building controls, panels, tools and terminals
- Independent input per player — keyboard+mouse, or either of two controllers
- Per-player crosshair, interact prompts, build indicators and craft timer
- Each player sees the other's body in their own view
- `F8` toggles split-screen, `F10` swaps which side each player is on

## Requirements

- Project P.I.T.T, a Godot **4.7.x** build (bytecode revision 101)
- Python 3.8 or newer
- Windows
- Internet access on the first run, to fetch [GDRE Tools](https://github.com/GDRETools/gdsdecomp)

## Build it

```bash
git clone https://github.com/SeedOfAnarky/projectpitt-splitscreen.git
cd projectpitt-splitscreen
python build.py
```

The script finds your Steam install automatically. If it can't:

```bash
python build.py --game "D:/SteamLibrary/steamapps/common/Project P.I.T.T"
```

The finished build lands in `build/ProjectPITT-SplitScreen/`. Run
`projectpitt.exe` from there.

| Flag | Effect |
| --- | --- |
| `--game <path>` | Point at the game folder explicitly |
| `--clean` | Discard `build/` and start over |
| `--dev-test` | Include the diagnostic harness (see below) |

## Controls

Devices are assigned when the level loads, so plug controllers in first.
Press `F8` twice to re-detect if you plug one in late.

| Controllers | Player 1 | Player 2 |
| --- | --- | --- |
| Two | First controller | Second controller |
| One | Keyboard + mouse | The controller |
| None | Keyboard + mouse | Secondary keyboard layout |

Player one always keeps the game's own keybinds, including anything rebound in
the options menu. The secondary keyboard layout for player two is:

```
Move  arrows      Jump    Enter      Use/grab   .
Look  I J K L     Sprint  Numpad 0   Alt use    ,
                  Crouch  /          Rotate     ;
Interact  `       Equip   [          Place      ]
Torch     U       Zoom    = and -
```

## How it works

The game asks Godot's global `Input` singleton whether an action is held. That
is fine for one player and cannot answer for two. The mod adds a per-player
**input router** that evaluates the game's own `InputMap` actions against a
single device, and patches the player, camera and interact-ray scripts to ask
their router instead. With no router attached the code falls through to the
original behaviour, so single-player is unchanged.

Rendering uses two `SubViewport`s sharing the root viewport's `World3D`. The
real cameras stop being current and instead drive a mirror camera in each half.
The halves are positioned by hand rather than by a container, because a
container re-sort resizes the viewports and reallocates their render targets.

Player two is a `duplicate()` of the real in-world player node rather than an
instance of `player_controller.tscn`, which lacks several children the world's
player has.

Full write-up: [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)

## Known limitations

- Shared readouts (money, combo, notifications) draw on player one's half only
- Pause and the upgrade terminal are shared full-screen windows; either player
  opening one affects both
- Anything the game resolves as "the player" gets player one — some scripted
  sequences, the elevator, the security room, a few proximity triggers
- Saves store player one's position; player two starts next to them on load
- 3D audio is mixed from player one's position
- Steam achievements remain tied to the one signed-in account

## Development

`python build.py --dev-test` adds a harness that boots straight into the level
and writes a report to `%APPDATA%/Godot/app_userdata/Project P.I.T.T/ss_diag.log`,
covering player spawning, input routing, viewport setup, HUD wiring and the
side swap. Useful because the split only activates once a level loads.

Every patch site asserts an exact match count, so a game update that moves the
patched lines fails the build loudly rather than shipping something broken.

Note that a headless run uses a dummy renderer and cannot reproduce
GPU-related faults.

## Legal

This repository contains only original mod code and a build script. It ships no
game code, assets or binaries, and redistributes nothing belonging to the
developer. The build script operates solely on a copy you already own, on your
own machine.

Mod code is MIT licensed — see [LICENSE](LICENSE). Project P.I.T.T is the
property of its developer and is not covered by that license.
