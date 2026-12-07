# Funny Steps prototype

Run `build/Funny Steps.exe` on Windows, keeping `Funny Steps.pck` beside it. The build bundles the Godot executable, so a separate installation is not needed. The project source can be opened with Godot 4.4.1.

To rebuild both files locally, run `powershell -NoProfile -File .\rebuild.ps1` from the project directory. If Godot is installed elsewhere, pass `-Godot 'C:\path\to\Godot_v4.4.1-stable_win64_console.exe'` or set FUNNY_STEPS_GODOT. Keep the matching graphical Godot executable beside the console executable. Close Funny Steps before replacing a running build. The rebuild keeps the current project version.

Local rebuilds create a `Funny Steps.pck.local` marker beside the package to keep the published updater from replacing work in progress. When distributing the game, share `Funny Steps.exe` and `Funny Steps.pck` together.

The distributed Windows game offers an update only when the server has a higher version number. The offer appears at the main menu, so it will not interrupt a race or lobby. If accepted, the game verifies the download and restarts. The previous package is kept beside it as `Funny Steps.pck.previous`. Volume settings and other device data remain in the game's user data directory. A player who postpones the update will be asked again the next time the game starts.

To enable updates on an existing installation, distribute the updated `Funny Steps.pck` once alongside its matching `Funny Steps.exe`. Older builds cannot update themselves until they receive this package. Automatic updates replace game content and scripts, not the Godot executable; a change to the engine or executable requires distributing a new executable separately.

Choose **Play solo** to open Run Settings and select two to four total racers. The other racers are bots. Choose a race and specialty before the turn-order guess. Bots choose their combinations randomly. For multiplayer, choose **Browse multiplayer lobbies**, enter a display name, and create or join a lobby. Public and private waiting rooms appear in the list; private rooms require the owner's invite code. The owner can choose two to four racers, chat, and start with bots filling empty seats. If the owner leaves before starting, the waiting room closes.

When an online connection drops during a race, the game retries automatically and reclaims the same seat on the same device. A bot takes over while the player is away. If every player disconnects, the race stays available for ten minutes. Lobby chat, game state, and the recent turn log are kept in memory only; no action history or replay is saved to disk. A server restart ends active lobbies and races.

Press **Esc** to open settings and adjust music or effects volume. Volume settings are saved on this device. During a race, the settings menu also offers **End run** for solo play or **Concede** for multiplayer. Conceding records a loss and informs the other players; a conceding racer's turns are skipped. If the lobby creator concedes, everyone is notified and the lobby closes.

Each round has a shared terrain placement phase followed by each player's magic and movement turn. By default, each racer starts with five terrain cards and two magic cards. Terrain and magic appear in separate groups in your hand, with each card shown individually. Drag terrain onto a tile, or select it and click a tile. Play a magic card from your hand, choose any required option, or roll without magic. Use **Discard** before rolling to gain one reroll per card discarded. A reroll replaces one movement or combat die once. Use it before moving or confirming a combat roll. Click a highlighted tile to move. The camera follows your racer; drag the track or use the arrows at its edges to look elsewhere. Defeat the guardian blocking column 49 before racing to the finish in column 50. The default terrain deck contains 240 cards.

In **Run Settings**, set the starting terrain and magic cards per racer and open each deck tab to enable cards or change their copy counts. The **Tiny**, **Small**, **Default**, and **Extra large** presets set both decks to 36/15, 120/27, 240/46, and 480/92 terrain and magic cards respectively. Presets restore all card types and keep your starting-hand counts. Switching a card off removes its copies from the deck and remembers the count for when it is re-enabled. Each deck must cover the starting hands for all racers, including bots. In an online waiting room, only the host can open **Edit run settings** and save changes before starting.

Rules chosen for the prototype: terrain may not be placed on occupied tiles or on the start, guardian, or finish columns; every player must retain an ordinary route to the finish. Jump crosses one pit straight forward and may be used once per turn. It costs one point, or two when landing on marsh or swamp. Played terrain does not return to the deck. If no cards are available to draw, no card is drawn. Guesses are visible to all connected clients. Each racer sees their own hand.

Click a terrain card to select it, or drag it onto the track. During movement, click a highlighted destination or use WASD for straight moves. Numbers on highlighted tiles show movement costs. An exclamation mark warns that quicksand ends movement. Drag the track or hover over either edge and click the arrow to scroll. At the finish, the host can start another race.

Swamp, Forest, and Graveyard each cover four tiles in a 2×2 square. Aim at the top-left tile. Swamp costs two movement points per tile. Forest costs one point per tile and hides your position from other racers while you are inside it. Ice cracks when a player enters it and becomes a pit when that player leaves. Entering quicksand spends all remaining movement points. Graveyards stop mana regeneration, Cursed Ground blocks spellcasting and spreads one tile per turn within a 3×3 area, and Snow limits vision to three orthogonal steps in any direction. A Bridge covers a pit or quicksand tile and makes it passable for one movement point. Terrain placement keeps an ordinary route open even after every ice tile has become a pit.

Terrain cards can replace existing terrain on unoccupied tiles between the start and finish. Stone, Pit, Quicksand, and Cracked Ice are protected from replacement. Bridges can still cover Pit and Quicksand. A placement changes only the tiles within the card’s footprint.

Meadow grants one movement point each time a racer enters it. Entering still costs the usual one point, so the racer needs a point available to step onto it.

Haste adds two movement points to a single die roll. Slow subtracts two points from a chosen opponent's next roll, to a minimum of zero. Multiple Slow cards stack. Dual Wielding adds a second die to the roll and appears twice in the default magic deck. Telekinesis reaches three tiles ahead or behind you in your lane. Drag it onto an outlined obstacle, or select it and click the obstacle to push its entire footprint one tile toward the finish before rolling. The push needs clear space and must leave an ordinary route for every racer.

Nuke appears once in the default magic deck. Drag it onto any board tile, or select Nuke and click a tile, to turn that tile into Wasteland before rolling. It can clear Stone, Pit, and Quicksand, and can also target occupied tiles and the start or finish. Wasteland only comes from Nuke and costs two movement points to enter.

Spells cost mana. A racer starts with full mana and restores one at the start of each spell and movement turn unless they are on a Graveyard.

| Mana | Spells |
| --- | --- |
| 1 | Agility, Horse, Telekinesis |
| 2 | Haste, Jump, Slow |
| 3 | Dual Wielding, Nuke, Wormhole |

Horse replaces the movement roll with one chess knight move. Wormhole opens an entrance on a traversable tile before the guardian. Its hidden exit can appear in any lane, up to three columns behind or five ahead. Entering the first portal reveals the exit and teleports the racer. After that, both ends work in either direction.

After every fifth completed round, a catch-up event grants the trailing racer a movement point, mana, or a card and takes the same type of resource from the leader. Movement changes apply to each racer's next movement roll. Tied positions are settled randomly for the event.

## Monsters

After all racers finish the round, one eligible, unoccupied tile within six columns of each active racer can spawn a monster. The base odds range from 12% to 38% by terrain, with a 20 percentage point bonus when the tile is up to six columns ahead of an active racer. Every eligible tile can hold a monster. Monsters patrol one orthogonally adjacent tile at a time, returning to their spawn on the next turn when the tile is free. Every monster shows its own glyph from spawn through patrol. Hover over any monster to see its attack threshold, HP, and damage.

Entering a monster tile pauses movement. The encounter displays both health bars and the latest die result. Roll **Attack** to meet the monster's threshold and subtract your damage from its HP. If it survives, roll **Block** and take the monster's damage on a result of 1–3. Repeat until one side runs out of HP. A defeated racer retreats toward the start and ends their turn. All active racers recover full HP when the next round begins. Wounded monsters retain their HP between encounters.

Choose **Avoid** before fighting to escape on a 4 or higher. You can also avoid on a 5 or higher after your first attack misses and you finish the block roll. Failed avoidance costs a random card. Other racers see a short outcome message, with the location hidden in forests or outside their Snow vision.

The Finish Line Guardian occupies all four lanes in column 49. It has 20–25 HP and deals six damage. Every racer must stop there while it lives. If it defeats you, it pushes you two columns back and ends your turn. Its remaining HP is shared across racers.

## Dedicated server

The Godot 4.4.1 headless server runs as `funny-steps.service` under `/opt/funny-steps`, behind a reverse proxy. The service templates in `deploy/` read `FUNNY_STEPS_BIND` from `/etc/funny-steps/server.env`; configure it to match the reverse proxy's reachable address. Service output is discarded and Godot file logging is disabled. Deploying new game scripts requires copying `project.godot`, `main.tscn`, and `scripts/` to `/opt/funny-steps/app` and restarting the service; restarting ends active races.

## Publishing client updates

From the project directory, run `powershell -NoProfile -File .\deploy.ps1`. This builds and verifies the Windows update package, installs and restarts the lobby server, then publishes the client update manifest. Use `-Target Server` for a lobby update only or `-Target Client` to publish the client update only.

Set `-Server user@example.com` or put `{"server":"user@example.com"}` in the Git-ignored `deploy/local.json`. Use your SSH key or SSH agent for authentication. The server account needs write access to the deployed app and releases, plus permission to restart `funny-steps.service` as root or through noninteractive sudo. Restarting the lobby ends active races.

Client publication increments the patch version in `project.godot`. Pass `-Version 1.0.0` to set it explicitly. Review the version before retrying a failed publication because the local version changes before export.

The `funny-steps-updates.service` unit serves releases from `/opt/funny-steps/releases` through Caddy over HTTPS. Publication retains the current package and at most two previous packages to limit disk usage. The service's bind address and Caddy proxy must match the Docker gateway if that network changes.
