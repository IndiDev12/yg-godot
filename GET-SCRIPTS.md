# Card scripts - NOT included in this archive

Card effects in this game are driven by Lua scripts (one `c<passcode>.lua`
per card) from the **ProjectIgnis / EDOPro CardScripts** distribution -
third-party AGPL-3.0 content. This source archive deliberately does NOT
redistribute that script pack: you can fetch it yourself in one step.

You do NOT need it to run the game: decks build, duels run and cards render
from the bundled card databases. A card without its script simply plays
without its scripted effects, and the client reports it once per card as an
informational warning ("no script for card cXXXX").

## How to install the pack (for full card effects)

1. Download the script pack: <https://github.com/ProjectIgnis/CardScripts>
   - green "Code" button -> "Download ZIP" (the `master` branch), or
   - `git clone https://github.com/ProjectIgnis/CardScripts.git`

2. Unzip it so the pack's ROOT - the files `constant.lua`, `utility.lua`,
   the `proc_*.lua` procedure files, plus the subfolders `official/`,
   `goat/`, `pre-errata/`, `pre-release/`, `rush/`, `skill/`,
   `unofficial/` - lands either

   - in the project's `script/` folder (create it - it is not part of
     this archive), or
   - in `user://script` - the per-user folder, e.g. on Linux
     `~/.local/share/godot/app_userdata/Card Game/script`, on Windows
     `%APPDATA%\Godot\app_userdata\Card Game\script` (create `script\`
     inside).

The engine searches `res://script` first and then `user://script`; roots
load in order and later definitions win, so a pack dropped into
`user://script` also overrides a pack sitting in the project folder.
The scriptlib (the root `.lua` files) is preloaded per duel; the
per-card `c*.lua` files are loaded on demand.

License note: the pack is AGPL-3.0 (`COPYING` inside the pack) - that is
exactly why this archive leaves it out and points to its upstream source
instead.
