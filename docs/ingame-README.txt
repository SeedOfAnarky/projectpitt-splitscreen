PROJECT P.I.T.T - LOCAL SPLIT-SCREEN
====================================

This is a self-contained modded copy of the game. It does not touch your Steam
install and there is nothing to install or uninstall. Your Steam copy stays
exactly as it was.

To play: double-click projectpitt.exe in this folder.


HOW TO USE
----------
Start or load a game as normal. As soon as the level loads, the screen splits
in two and a second player appears next to the first.

F10  swaps sides: player one and player two trade halves of the screen
F8   toggles split-screen off and back on

The swap is on F10 rather than F9 because the game already binds F9 to
quick-load. Swapping briefly freezes the game for a few frames while it moves
the two views; that pause is deliberate.

The side order sticks if you toggle split-screen off and back on.


CONTROLS
--------
Devices are assigned automatically at the moment the level loads, so plug in
your controllers before starting a game. If you plug a pad in late, press F8
twice to tear the split down and rebuild it, which re-detects everything.

Two controllers:
  Player 1 = first controller
  Player 2 = second controller

One controller:
  Player 1 = keyboard + mouse (your own keybinds, exactly as configured)
  Player 2 = the controller

No controllers, two players on one keyboard:
  Player 1 keeps the normal keyboard + mouse controls.
  Player 2 uses:
    Move           Arrow keys
    Look           I / J / K / L
    Jump           Enter
    Sprint         Numpad 0
    Crouch         /
    Interact       ` (backtick)
    Equip          [
    Use / grab     .           (the left-mouse action)
    Alt use        ,           (the right-mouse action)
    Rotate held    ;           (the middle-mouse action)
    Place          ]
    Snap rotate    P
    Reset rotation O
    Torch          U
    Zoom in / out  = and -

Player 1's keybinds are read live from the game's own options menu, so
rebinding in-game works normally for player 1.


WHAT PLAYER 2 CAN DO
--------------------
Player 2 is a real copy of the game's player, not a stripped-down stand-in, so
it runs the game's own movement, camera and interaction code. That means player
two gets the full moveset: walking, sprinting, crouching, sliding, jumping,
footsteps, the torch, grabbing and throwing objects, the rotate/snap building
controls, panels, equipping tools and using terminals.

Each half of the screen has its own crosshair, interact prompt and build-mode
indicators, and each player sees the other player's body in their own view.


KNOWN LIMITATIONS
-----------------
These are real limits of the current build, worth knowing before you play:

- The shared readouts (money, combo meter, notifications) are drawn on player
  one's half only. Player two gets the crosshair, the interact prompt, the
  build indicators and its own craft timer.
- The craft timer follows whoever is actually using the bench, so player two
  crafting shows the bar on player two's half.
- The upgrade terminal is a single shared full-screen window. Whoever opens it
  drives it, and it covers the whole screen for both players.
- Pause and the upgrade terminal UI are global. Either player opening them
  pauses the game for both, and they draw across the whole window rather than
  one half. Player two cannot open the pause menu on the keyboard profile.
- On-screen button prompts now show each player's own device, so the keyboard
  player keeps keyboard keys even while the other player uses a controller.
- Anything the game looks up as "the player" resolves to player one. That
  covers some scripted sequences, the elevator, the security room and a few
  proximity triggers.
- Saves record player one's position. On load, player two starts next to
  player one.
- 3D audio is mixed from player one's position.
- Steam achievements and stats are still tied to the one signed-in account.

Verified: the mod loads and runs with no script errors, both players spawn with
independent input, both viewports and per-player HUDs are created, and the
spawn no longer triggers the level's fail-safe penalty. Controller handling was
written against the game's own gamepad code but has not been exercised with
physical pads.


HOW IT WORKS
------------
The game normally asks the global Input singleton whether an action is held,
which cannot answer for two players at once. The mod adds a small per-player
input router that evaluates the game's own InputMap actions against one
specific device, and patches the player, camera and interact-ray scripts to ask
their router instead of the global singleton. With no router attached the code
falls back to the original behaviour, so single-player is unchanged.

Rendering uses two SubViewports that share the world, each with a mirror camera
that follows one player's real camera.
