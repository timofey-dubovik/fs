# Funny Steps prototype

Run `build/Funny Steps.exe` on Windows, keeping `Funny Steps.pck` beside it. The build bundles the Godot executable, so a separate installation is not needed. The project source can be opened with Godot 4.4.1.

The Windows game checks the server for a newer game package and asks before installing it. The offer appears at the main menu, so it will not interrupt a race or lobby. If accepted, the game verifies the download and restarts; the previous package is kept beside it as `Funny Steps.pck.previous`. Volume settings and other device data remain in the game's user data directory. A player who postpones the update will be asked again the next time the game starts.

To enable updates on an existing installation, distribute the updated `Funny Steps.pck` once alongside its matching `Funny Steps.exe`. Older builds cannot update themselves until they receive this package. Automatic updates replace game content and scripts, not the Godot executable; a change to the engine or executable requires distributing a new executable separately.

Choose **Play solo with 3 bots** to start immediately. Characters are assigned randomly each race. For multiplayer, choose **Browse multiplayer lobbies**, enter a display name, and create or join a lobby. Public and private waiting rooms appear in the list; private rooms require the owner's invite code. The owner can choose two to four racers, chat, and start with bots filling empty seats. If the owner leaves before starting, the waiting room closes.

When an online connection drops during a race, the game retries automatically and reclaims the same seat on the same device. A bot takes over while the player is away. If every player disconnects, the race stays available for ten minutes. Lobby chat, game state, and the recent turn log are kept in memory only; no action history or replay is saved to disk. A server restart ends active lobbies and races.

Press **Esc** to open settings and adjust music or effects volume. Volume settings are saved on this device. During a race, the settings menu also offers **End run** for solo play or **Concede** for multiplayer. Conceding records a loss and informs the other players; a conceding racer's turns are skipped. If the lobby creator concedes, everyone is notified and the lobby closes.

Each round has a shared terrain placement phase followed by each player's magic and movement turn. Terrain and magic appear in separate groups in your hand, with each card shown individually. Drag terrain onto a tile, or select it and click a tile. Play a magic card from your hand, choose any required option, or play the roll card without magic. Click a highlighted tile to move. The camera follows your racer; drag the track or use the arrows at its edges to look elsewhere. Reaching column 50 wins. The terrain deck contains 240 cards.

Rules chosen for the prototype: terrain may not be placed on occupied tiles or on the first and last columns; every player must retain an ordinary route to the finish. Jump crosses one pit straight forward, costs one point (two if landing on marsh), and may be used once per turn. Terrain stays in place, so played terrain does not return to the deck. If no cards are available to draw, no card is drawn. Guesses and game state are visible to all connected clients.

Click a terrain card to select it, or drag it onto the track. During movement, click a highlighted destination or use WASD for straight moves. Numbers on highlighted tiles show movement costs. An exclamation mark warns that quicksand ends movement. Drag the track or hover over either edge and click the arrow to scroll. At the finish, the host can start another race.

Swamp covers four tiles in a 2×2 square. Aim at its top-left tile and pay two movement points each time you enter a covered tile. Ice cracks when a player enters it and becomes a pit when that player leaves. Entering quicksand spends all remaining movement points. Terrain placement keeps an ordinary route open even after every ice tile has become a pit.

Meadow grants one movement point each time a racer enters it. Entering still costs the usual one point, so the racer needs a point available to step onto it.

Haste adds two movement points to a single die roll. Slow subtracts two points from a chosen opponent's next roll, to a minimum of zero. Multiple Slow cards stack. Dual Wielding adds a second die to the roll and appears twice in the 30-card magic deck.

## Dedicated server

The Godot 4.4.1 headless server runs as `funny-steps.service` under `/opt/funny-steps`, with Caddy forwarding `wss://bladelores.duckdns.org/funny-steps` to port 23570 on the `music_web` Docker gateway. The service unit is in `deploy/funny-steps.service`. Its bind address and the proxy address in `D:/code/my_cloud_music/config/Caddyfile` must both match that gateway if the Docker network is recreated. Service output is discarded and Godot file logging is disabled. Deploying new game scripts requires copying `project.godot`, `main.tscn`, and `scripts/` to `/opt/funny-steps/app` and restarting the service; restarting ends active races.

## Publishing client updates

From the project directory, run `pwsh -NoProfile -File deploy/publish.ps1 -Godot 'C:\path\to\Godot_v4.4.1-stable_win64_console.exe'`. The script increments the patch version in `project.godot`, exports the Windows package, uploads and verifies it, then publishes its manifest. Pass `-Version 1.0.0` to set a specific version instead. The version is changed before export and remains in `project.godot` if publishing fails; review it before retrying. Commit the updated version after a successful release. The script uses the configured SSH access to the game server. Publish compatible server changes separately using the dedicated-server procedure above.

The `funny-steps-updates.service` unit serves releases from `/opt/funny-steps/releases` through Caddy over HTTPS. Publication retains the current package and at most two previous packages to limit disk usage. The service's bind address and Caddy proxy must match the Docker gateway if that network changes.
