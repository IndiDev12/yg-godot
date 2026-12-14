# Deck Editor - Documentation

User and configuration documentation for the YGOPRO card deck editor +
duel platform (Godot 4.6 project). Open the project in Godot 4.6 and run
the main scene `res://scenes/Home.tscn` (F5).

| Document             | Contents                                                        |
|----------------------|-----------------------------------------------------------------|
| [usage.md](usage.md) | How to use the editor: decks, search, preview, settings, keys   |
| [configuration.md](configuration.md) | Data sources (card database, ban lists, card images), all persisted settings keys, project layout |
| [themes.md](themes.md)     | The theme system: editing a theme, creating a new one, texture reference, fixed alpha rules |
| [wallpapers.md](wallpapers.md) | The wallpaper system: the five wallpaper types and how to create each one |
| [duels.md](duels.md) | The duel platform: setup dialog, the duel scene, videos / VFX / lua scripts |
| [round18.md](round18.md) | Round 18 release notes: engine freeze fixes, script-pack sub-folders, the reference duel field |
| [round19.md](round19.md) | Round 19 release notes: outlined-zone field, working phase buttons, the real contextual menu |
| [round20.md](round20.md) | Round 20 release notes: card backs, the paced duel flow, the phase bar, action icons, pile reasons, pre-Pendulum only |

Quick pointers:

- Where themes live: `assets/themes/` (see [themes.md](themes.md))
- Where wallpapers live: `assets/wallpapers/` (see [wallpapers.md](wallpapers.md))
- Where card data lives: `cdb/` - every `*.cdb` file is loaded, names
  and file count do not matter (see [configuration.md](configuration.md))
- Where ban lists live: `lflist.conf` (see [configuration.md](configuration.md))
- Where card images live: your pics folder, `<card id>.jpg` / `.png`
  (see [configuration.md](configuration.md))
- Where duel lua scripts live: `script/` (see [duels.md](duels.md))
- Where duel cutscene videos live: `videos/` (see [duels.md](duels.md))
- Where the duel engine binary lives: `bin/` (see `rust-extension/_.md`)
- In-project folder descriptions: every asset folder ships a `_.md` file
  describing its contents (e.g. `assets/themes/_.md`).

For AI agents working ON the project (not just using it), see `AGENTS.md`
in the project root and the `AGENT/` folder.
