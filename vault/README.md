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
