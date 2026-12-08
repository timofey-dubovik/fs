# Funny Steps knowledge vault

Read this file at the start of each session. Update it with durable knowledge before ending the session. Verify existing notes against the code if they conflict.

## Development

- The game lives at `D:\code\_gaming\funny steps`. The Tempo Adapter API workspace and the old ChatGPT folder are separate from the game.
- Moving an existing Codex chat into this project can require the user to confirm access to the chat's original workspace. When Codex reports that confirmation is required, the user must move the chat from the sidebar.
- Funny Steps uses Godot 4.4.1. Close the open Funny Steps game window as needed and test the project directly. Package a build only when explicitly requested.
- `scripts/main.gd` runs turns, combat, and the main UI. `scripts/race_board.gd` holds board rules such as placement and patrols. `scripts/board.gd` draws tiles and monsters.
- Terrain drag previews use the same placement offsets as board validation. Graveyard and Forest both show a 2×2 footprint even before the pointer reaches a valid placement.

## Gameplay decisions

- A day starts when the next full round enters terrain placement. Active players then return to full HP. Winning a fight preserves current HP. Losing leaves the player at zero HP, ends their turn, and pushes them back one tile for a regular monster or two for the guardian.
- Regular monster spawn attempts happen after all players finish the round. A monster uses the same species glyph on its spawn tile and on patrol. The final guardian has a crown glyph.
- Catch-up events fire every five full rounds. Monster victories award card drops. Themed monster rewards were discussed as ideas.
- Mana costs are 1 for Horse, Agility, and Telekinesis, 2 for Jump, Haste, and Slow, and 3 for Dual Wielding, Nuke, and Wormhole.

## Verification

- Run `race_rules_test.gd`, `encounter_test.gd`, and `smoke_test.gd` from the game directory through Godot with `--headless --path . --script <script>`. These cover rules, combat, and a full race.
- For layout changes, run the rules test without `--headless` at `--resolution 1269x910`. This exercises the four-lane board and panel sizing at the window size where clipping and shifts were reported.
- Combat results, HP changes, and the next action should become visible after the die stops rolling. Preserve panel geometry through Hidden status, hand-size changes, and spell or movement phase transitions.
- The race HUD keeps separate, fixed-height terrain and spell trays. Group duplicate cards by type, keep their counts visible, and fit distinct cards across the available width before showing page controls. Keep page changes local to the hand and preserve click, keyboard selection, and drag behavior. The rules test covers a stack of 40, page navigation across every terrain type, and stable board bounds.
- Card stacks show a single interactive face and up to three offset backs. Three copies show two backs. The card count stays visible for larger stacks. The local terrain phase highlights the terrain tray and the local magic phase highlights the spell tray. The inactive tray stays readable. Drag the map to pan and press Home to recenter.
- `BOARD.draw_terrain` paints terrain at both board and card scale. The map, terrain hand, and drag previews use the same artwork. Judge similar tiles side by side at game size, especially ice versus cracked ice and pit versus quicksand.
- The movement roll dialog shows the animated dice and point breakdown. Click anywhere or press Enter to dismiss it. Positive rolls also close automatically after the result has been shown. If a zero-point roll has an eligible reroll, it is highlighted in the race controls. In combat, only a failed roll with an eligible reroll offers a choice. The client confirms other pending rolls once the animation finishes. Server-side roll and reroll validation is independent.
- In the magic phase, drag any spell onto Discard for reroll, including a spell blocked from casting, or click the button to choose from a list. The terrain trade overlay keeps a terrain tray over the hand and blocks the board and normal race controls. Drag or select three individual copies and click any offered copy to put it back before confirming.
- On this Windows checkout, the Godot console executable is at `D:\code\Godot_v4.4.1-stable_win64.exe\Godot_v4.4.1-stable_win64_console.exe`. Use it with `--path .` to test the current project source.
- Run `powershell -NoProfile -File .\rebuild.ps1` for a local rebuild. The script checks PATH, the Godot archive folder two levels above the checkout, and the temporary Godot test folder. Override discovery with `-Godot` or `FUNNY_STEPS_GODOT`. To verify the packaged UI, run the console executable with `--headless --main-pack <absolute path to Funny Steps.pck> --script <absolute path to race_rules_test.gd>`. The Windows export excludes test scripts, so use the external test path. A direct engine `--quit-after` run emits a shutdown resource warning on both the previous and current packages. The rules test and graphical UI check pass when they free the game before quitting.

## Releases

- Version 0.0.6 was published on 2026-12-08 with the updated race UI, terrain art, trade and discard controls, and combat confirmation flow. The lobby reported 0.0.6 and active status. The downloaded package matched the local export and public manifest at 4,414,432 bytes with SHA-256 `ee039355b54242457a2c58ff564eeb6ed206b813a0c4a2815b232aca719c8ee1`. The packaged race rules test passed. Two clients passed private room setup, run settings, character selection, race synchronization, and host concession against the live lobby.
- Version 0.0.5 was published on 2026-12-07. The lobby service was restarted with the matching gameplay code. The public package matched the manifest and local export, and two clients passed character selection, gameplay synchronization, and host concession against the live lobby.
- Use the documented `deploy.ps1 -Target All` workflow for changes to gameplay shared by client and lobby. It rebuilds and uploads the package, installs the lobby update, then publishes the client manifest. It uses the Godot 4.4.1 Windows console executable and reads the SSH target from ignored `deploy/local.json`. After a failed attempt, check the live manifest and pass the intended `-Version` explicitly on retry.
- Restarting `funny-steps.service` ends in-progress races. Verify its active status and deployed version, then download the public package and compare the manifest's SHA-256 and byte count. For a live multiplayer check, use a uniquely named private room and end it by conceding as host.
