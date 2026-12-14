# Duels

How duels are set up and played from the Home menu: the menu, the
setup dialog, the ocgapi duel engine (the `gd_ocg` Rust GDExtension
wrapping ygopro-core) and the 3D duel scene. Networking arrives later
(see [round18.md](round18.md) for the engine fixes,
[round19.md](round19.md) for the outlined-zone field / phase strip /
menu rework, and "What comes next" at the bottom).

## 1. The Home menu

The Home menu is the app's start screen:

- **Deck Editor** - opens the deck editor (everything described in
  [usage.md](usage.md)).
- **Duel Server** - opens the duel setup dialog (below).
- **Quit** - closes the app.

The wallpaper, theme, music and interface sounds are the same systems
as inside the editor (see [themes.md](themes.md) and
[wallpapers.md](wallpapers.md)) - the editor's Settings dialog remains
the place to change them.

## 2. The Duel Server dialog

An EDOPro-style duel setup window. Every field is remembered between
runs.

- **Player**
  - **Nickname** - your player name (default `Player`).
  - **Deck** - one of your `.ydk` decks from the deck folder (see
    [configuration.md](configuration.md)); **Refresh** re-lists the
    folder. Without at least one deck the dropdown shows
    "No decks found" and **Start Duel** stays disabled.
- **Host / Join tabs** - how the duel is connected:
  - *Host*: the port to host on and an optional room password.
  - *Join*: the server IP and port to connect to.
  - The ACTIVE tab decides the role of the confirmed setup (host or
    join) - nickname and deck are shared by both tabs.
- **Duel Rules**
  - **Duel mode** - how the practice duel is laid out (see below):
    *Single Duel (1 vs 1)*, *Tag Duel (2 vs 2 teams)* or *Self Duel
    (play both sides)*.
  - **Partner deck** - (tag duels) the deck your tag partner plays;
    both teams' second duelists use it. Defaults to the same deck as
    yours.
  - **Opponent deck** - (self duels) the deck your other self plays
    on the far side - pick a different deck and each side duels with
    its own strategy. Defaults to the same deck as yours.
  - **Format** - pre-Pendulum rule sets only (project rule): *GOAT
    (2005 classic)*, *Master Rule 1 (2000)* or *Master Rule 3 (2011,
    pre-Pendulum)*. The field is the classic 5 monster / 5 spell zone
    layout WITHOUT extra monster or pendulum zones.
  - **Life points**, **Starting hand**, **Draw per turn**.
  - **First turn attack allowed** and **No shuffle (test hands)**
    rule flags.

**Start Duel** saves every field and hands the whole setup to the duel
starter. **Cancel**, the Escape key or clicking the dark backdrop close
the dialog without saving.

### Persisted settings keys (user://settings.cfg)

Plain `key=value` lines, like every other setting (see
[configuration.md](configuration.md) section 6).

| Setting             | Key                      | Default    |
|---------------------|--------------------------|------------|
| Nickname            | `duel_nickname`          | `Player`   |
| Deck name           | `duel_deck_name`         | first deck |
| Partner deck        | `duel_partner_deck_name` | same deck  |
| Opponent deck       | `duel_opponent_deck_name`| same deck  |
| Duel mode           | `duel_mode`              | `single`   |
| Host port           | `duel_host_port`         | `7911`     |
| Room password       | `duel_room_password`     | *(empty)*  |
| Join IP             | `duel_join_ip`           | `127.0.0.1`|
| Join port           | `duel_join_port`         | `7911`     |
| Format              | `duel_format`            | `GOAT`     |
| Life points         | `duel_lp`                | `8000`     |
| Starting hand       | `duel_hand`              | `5`        |
| Draw per turn       | `duel_draw`              | `1`        |
| First turn attack   | `duel_flag_attack_first` | `0`        |
| No shuffle          | `duel_flag_no_shuffle`   | `0`        |

The stored format values are `GOAT` / `MR1` / `MR3` (pre-Pendulum
sets only - the newer MR4/MR5 ids stay known to the engine but are no
longer offered); the duel mode values are `single` / `tag` / `self`;
the boolean flags are stored as `1` / `0`.

## 3. Duel modes

**Single (1 vs 1)** - the classic duel: you on the near field, the
practice dummy on the far field. Every prompt is yours; the opponent
side is auto-played (its forced decisions pass, its simple selects are
answered by the engine's simple-AI flag).

**Tag (2 vs 2)** - TAG FORCE style team duel: your team (you + a
partner) against another team of two. Each TEAM shares one field and
one life point pool, and each team's duelists hand their decks over
every time the team's turn comes around - the engine announces the
hand-off (`MSG_TAG_SWAP`), the board re-renders the swapped deck /
hand / extra, and the HUD says who is now playing ("Tag swap - Partner
takes over for your team"). You control BOTH duelists of your own
team; the opposing team stays auto-played. Deck setup: your deck for
each team's first duelist, the **Partner deck** for each team's second
duelist (so both teams are "you + partner" symmetrical - pick two
different decks for a real mirror match).

**Self (play both sides)** - you play BOTH players of a 1 vs 1:
every prompt is yours (both hands stay face-up), and at every turn
change the CAMERA SWINGS around the field so the side whose turn it
is sits at the near side. The HUD's turn line and prompt bar always
say which side you are currently playing ("Player (A)'s turn"), and
the plates show the two DECK names so you always know which side
you are looking at. Pick an **Opponent deck** and the two sides play
genuinely different decks (falls back to your own deck when left on
the default).

## 4. The duel scene (offline practice)

**Start Duel** opens the duel scene. The duel engine is the real
ocgapi (ygopro-core v11, the EDOPro core) compiled into the project
and wrapped by the Rust GDExtension in `rust-extension/` - card lua
scripts load from `script/` (see `script/_.md`).

Scene layout (reference: the old Godot 3.5.x dueling field project /
`duel_fieldv2026.tscn`):

- **Left pane** - the SAME card preview you know from the deck
  editor, behind the same draggable splitter.
- **Right pane** - the 3D view: your field at the bottom, the
  opponent's at the top, decks / extra / graveyard / banished piles
  at the sides (each pile tile with its name + live COUNT badge), both
  players' hands at the bottom / top edge - every hand card is a
  PER-CARD BILLBOARD that faces the camera from its own slot, the old
  Tag Force "orthogonal hand" look: every card reads as a flat, full
  rectangle whatever its position in the row, and the WHOLE card is
  mouse-pickable. In SELF duels the far side's hand stays COVERED until
  the view swings there: every turn change, and temporarily while the
  other side answers a quick-effect prompt.
  The HUD overlays the 3D view: player plates with life point bars,
  turn + phase, the status line (top) and the PHASE BUTTON BAR.
- **Camera** - the SubViewport is a WINDOW, not a zoom driver: the
  framing is solved once for the reference view size (the custom
  minimum of view width); a pane WIDER simply shows more of the 3D
  world (no zoom in / out), a pane NARROWER pushes the camera back so
  the field recedes (still no zoom-out) while the near hand row rides
  along the view axis and keeps its distance. The view sits a little
  above the content so the near hand's bottoms crop at the frame
  edge, like the reference screenshot's hand strip.
- Every zone is an **outlined SQUARE plane** (0.72 units) in the
  FORMAT-DRIVEN arrangement (all mirrored across the center line):
  - the monster row and the spell/trap row of square zones - **5
    columns, or 3 in Speed Duel**;
  - **left corner column**: the FIELD zone at the monster row depth
    (in front of the extra deck), the EXTRA DECK pile at the BACK
    corner (behind the spell/trap row), and - Pendulum era only - the
    LEFT PENDULUM tile at the spell row depth (between the field zone
    and the extra deck);
  - **right corner column**: the DECK pile at the BACK corner (behind
    the last spell/trap zone), the GRAVEYARD at the monster row depth
    (in front of the deck), the BANISHED pile one step further toward
    the center (in front of the graveyard), and - Pendulum era only -
    the RIGHT PENDULUM tile at the spell row depth (between the
    graveyard and the deck);
  - **Link formats (MR4 / MR5)**: the two shared EXTRA MONSTER zones
    sit in the center strip IN FRONT OF the fourth monster column of
    each side, and the OUTER spell/trap zones double as the pendulum
    zones (marked with a P badge - no dedicated pendulum tiles);
  - the gap between the two fields holds only the phase console - a
    custom 3D HBox row of billboard pill buttons that sits ON the
    center strip, exactly on the middle monster zone's horizontal
    center.
- Every deck / extra / graveyard / banished tile carries a centered
  **ALWAYS-ON-TOP stack counter** - a billboarded label with the live
  card count, floated clear of the meshes: readable through the pile
  whatever its height, projected toward the camera like a holographic
  counter. Every monster zone's LEVEL / RANK and ATK / DEF texts
  render with the SAME recipe (full billboards floated above the
  zone), so they stay readable from any view angle.
- **Resources**: board card meshes use DOWNSCALED art (176x256, the
  new `ThumbnailLoader.get_texture_small` pipeline); a card's art is
  requested only when it can be seen or is about to be revealed
  (viewed hand + both extra decks + each deck's top 3 are
  prefetched). Deck piles stay cover-only until revealed. The
  engine is fed ONLY the ydk decks' cards (+ alias targets + every
  token) - never the whole cdb.
- **Shuffle**: the CLIENT shuffles each ydk before feeding and
  mirrors the SAME order into the engine (verified at the C level:
  the core never shuffles a fed deck, so the mirror is exact and
  the deck top - the next draws - is known for prefetch). Shuffle /
  reverse effects re-read the true order via a query. NOBODY
  shuffles decks or hands manually.

The duel FLOW is played back like a duel (no rigid scene): every
parsed engine event runs through the event timeline in order, with
small holds between the steps -

- **Turn changes** show the big "YOUR TURN" / "OPPONENT'S TURN"
  banner (blue / red color flashes - the reference `turn_change`)
- **Phase changes** show the phase name banner zooming in (the
  reference `phase_change`)
- **Draws** deal card by card from the deck pile into the hand
  (staggered flight tweens; the cards SPAWN at the deck top)
- **Moves** arc from the source slot to the destination (mill,
  tribute, grave, banish ...) - new cards spawn at their SOURCE slot
- the prompt UI (action panel, yes/no, picks) only appears once the
  playback drained

The **phase buttons** are real 3D BILLBOARD BUTTONS sitting IN the
strip between the two players' fields (no 2D layer): a custom 3D HBox
row of six pill quads - DP / SP / M1 / BP / M2 / EP with the reference
project's button textures - that faces the camera from either side
(self mode swings the view every turn) and is picked through real 3D
physics (hover highlights the pill, clicking drives the engine). The
row is exactly centered on the middle monster zone's horizontal
center. The current phase
is lit; BP / M2 / EP are clickable exactly when the engine allows
the switch, the rest of the time they show the flow dimmed.
Keyboard: B / M / E.

Responsive behavior (try dragging the splitter!):

- the hand row stays EXACTLY CENTERED on the middle spell/trap zone's
  horizontal center at every separation - the row is solved by a real
  3D HBox container that centers on the FULL row width (cards + gaps)
- the hand keeps its MAX separation until the 3D pane runs out of
  space, then the separation shrinks in real time - all the way into
  OVERLAPPING cards (HBox-of-controls behavior), and the cards stack
  left-to-right: each card sits a hair closer to the camera than its
  left neighbor, so every card draws ON TOP of the card to its left
  (the pick ray hits the top card first, exactly like a 2D hand row)
- the hand row never grows wider than the side columns' inner edges
  (the right edge of your extra deck zone to the left edge of the
  main deck zone)
- the life point bars share the pane's width, so they tighten with it
- cards render at TRUE size (no projected-size scaling)

Interacting with cards:

- **Hover** a 3D card (or move the keyboard focus onto it) - the card
  preview shows it, exactly like in the deck editor. Hidden cards
  NEVER preview: the opponent's set cards, the opponent's hand and
  anything but the TOP card of a pile stay private. YOUR OWN set cards
  DO preview (the owner knows what they set - round 27: set cards
  render face-down for BOTH sides, and the hover / focus preview is
  how the owner peeks).
- **Click** a card - the reference `hover_on`-style ACTION PANEL opens
  AT THE CARD: a row of action ICON buttons (normal summon / special
  summon / activate / set / defense set / attack / view - only the
  actions the engine currently allows) plus the card's framed image.
  A HAND card's contextual box opens WITHOUT the preview (the hand is
  right there) - just the action icons.
- **Click** a pile (tile or top card) - the pile menu offers
  **View ...** and opens the pile viewer popup: ONE HORIZONTAL
  SCROLLING ROW of card images (downscaled 3D art, lazy - a
  40-card pile never decodes 40 full images); grave / banished
  entries each show
  WHY the card got there, decoded from the ocgapi's reason bitmask -
  EVERY reported case reads its own message: destroyed by battle /
  by an effect / by the game rules, discarded (hand limit) / as a
  cost / by an effect, tributed for a Summon / as a cost / by an
  effect, used as Fusion / Synchro / Xyz / Ritual / Link material,
  drawn, returned, replaced, redirected, control changed, sent by
  damage, by the game rules, by an effect ... Hovering an entry
  previews it. Decks show covers only (hidden information), your own
  extra deck shows its faces. The popup EXPANDS HORIZONTALLY with its
  content and, once it touches the pane's boundary (with padding),
  the horizontal scroll carries the rest.
- **Outside click** - ANY press that does not land on an open popup
  (action panel, context menu, pile viewer) closes it, and the same
  click still reaches the card under the cursor
- **"A card can be activated in response"** - the CENTERED response
  popup: one THUMBNAIL per activatable card, each carrying an overlay
  BADGE at the bottom of the thumbnail telling WHERE that card is
  (whose hand / field / graveyard ...), plus the Pass button. Forced
  activations show the note instead of Pass. It expands horizontally
  with its content like the pile viewer, and never covers the acting
  player's hand strip.
- **Card-selection popups (R28)** - when the engine asks you to pick
  cards you cannot click on the 3D board (from the DECK / GRAVEYARD /
  EXTRA DECK / BANISHED pile, the far side's hand, or a mix with
  field / hand cards), the same thumbnail popup opens for the PICK
  ITSELF: one entry per selectable card (location badge included),
  click to toggle (min / max / cancelable respected), a "picked" gold
  frame marks the pick set, and Confirm / Cancel send the answer.
  Pile-deep cards are exactly the case the 3D board cannot answer -
  only pile TOPS are clickable on the board - so the popup IS the way
  to pick those. The popup sits NEAR the pile(s) the selection comes
  from and never over your hand. Field / own-hand picks keep the 3D
  glow flow (the popup only appears when pile cards are involved).
  The 3D board and the popup pick the SAME set - picked cards glow
  steady gold on the board too.
- **Self mode view switching (R28)** - when the OTHER side (player B)
  must answer during A's turn, the view swings to B's side for the
  answer (their hand becomes the near, clickable hand) and swings
  back to the turn player when the answer completes. Auto-answered
  prompts (counters, declarations) never swing.
- **Tribute / material picks (R29)** - tribute summons and synchro / xyz
  material selections are YOUR decision: the candidate monsters glow
  on the board (and appear in the thumbnail popup when they sit in a
  pile), you pick them, the bar tracks the count / running level sum,
  and Confirm sends them. No more automatic left-to-right picks.
- **Keyboard** - Tab / Shift+Tab cycle the card focus, the arrow keys
  move it spatially, Enter opens the action panel of the focused
  card, Escape closes menus / viewers / skips videos and CANCELS a
  card selection whenever the engine allows it (zone picks: Esc
  sends the cancel - the engine re-asks if it does not allow it)

Visual feedback:

- summons / activations show the big card reveal in the center of the
  3D view (cover flip, TAG FORCE style)
- summon / activate / destroy / negate / attack flashes play on the
  cards (simple colored planes for now - drop your own
  `scenes/duel/vfx/custom/<event>.tscn` to override them, see
  `scenes/duel/vfx/_.md`)
- summon / attack VIDEOS: drop `<passcode>-summon.ogv` /
  `<passcode>-attack.ogv` into `videos/` (see `videos/_.md`) - no
  videos ship with the project

Live card states (round 29):

- **Card-state badges** - a card whose effects are NEGATED carries a
  red "ban circle" badge on its 3D card (both faces) and in every
  popup thumbnail; a card that cannot be used carries the dark
  "forbidden" bar badge. The engine's own status word drives them, so
  they appear / disappear as effects come and go.
- **Activatable piles glow** - whenever the engine lists an activatable
  card that sits in your deck / extra deck / graveyard / banished
  zone, that pile's tile pulses gold. Its context menu gains
  "Activate (N)" next to View: pick one card in the popup, Confirm,
  and it activates.
- **Player state popup** - click a player plate (avatar) for the
  player's NON-DEFAULT states with reasons: cannot attack (first turn /
  announced restrictions), draw count this turn (with the causing
  card), normal summon used, special summons / attacks this turn, and
  the negated / forbidden cards by name.
- **Live preview values** - hovering a duel card shows its CURRENT
  values: ATK / DEF colored green / red while boosted / reduced, dark
  when the value was REPLACED ("?" turning into a number, "becomes X"
  sets); level / rank / pendulum scale color by sign; a replaced name
  shows the new name dark; a replaced monster type swaps the icon with
  a dark backdrop; changed attribute / card type just swap the badge.
- **Forced activations** - when a chain prompt is forced ("A/B player
  may respond - the activation is forced"), the Pass button
  disappears and you must pick a card (the engine does not accept
  passing a forced activation).

The practice opponent: your dummy partner passes its turns (its other
decisions are auto-answered by the engine's simple-AI flag). Tribute
and material selections are ALWAYS yours (R29). The remaining
advanced prompts (counter distribution, sorts, race / attribute / card
declarations) are still auto-answered with a status note - dedicated
UI for them is a later round. In tag duels the opposing team plays the
same way; in self duels there is no opponent - you answer everything.

Card scripts: the engine loads `c<passcode>.lua` card scripts on
demand, searching the script ROOT first and then every one-level
sub-folder of `res://script` and `user://script` (EDOPro pack layout:
`script/official/`, `script/goat/`, `script/unofficial/`, ...). The
scriptlib preloads per duel: every non-card `.lua` of the ROOT
(`constant.lua` + `utility.lua` first, then the `proc_*.lua` family)
AND every non-card `.lua` of each immediate sub-folder (R30 - the
ProjectIgnis pack ships `unofficial/proc_unofficial.lua` and
`rankup_functions.lua` there, and unofficial card scripts require
them). The full ProjectIgnis script distribution now SHIPS in
`script/` (R30) - card effects run out of the box; a newer pack can
still be dropped into `user://script` (roots load in order, the later
definitions win). Without a script pack a card still duels fine - it
simply plays without its scripted effects
ROUND 31 note - "unscripted" cards: even WITH the full current pack
installed, some cards (e.g. Pot of Greed, Upstart Goblin) ship NO
c*.lua in ANY distribution (verified against the ProjectIgnis master:
the bundled pack is byte-identical). The engine registers no ACTIVATE
effect for them, so they cannot activate - correct core behavior; the
client's status-line warning names them truthfully. - and the missing script is
reported once per card as a warning ("no script for card cXXXX - it
plays without its effects").

Multi-round release selects (R30): tribute / release selections the
engine drives one card at a time (SELECT_UNSELECT_CARD) are a real
player flow - the still-selectable cards glow on the board and list in
the thumbnail popup; every click answers one round and the engine
re-asks with the card moved to the picked list (click a picked card
again to take it back out), Finish ends the selection. Empty "may
respond" chain windows (nothing to chain) auto-pass with a status
line instead of opening a Pass-only popup.

Robustness (fixed round 18): the idle-prompt parser now reads the
core's reposition list with the correct 7-byte entry (a 10-byte read
desynced the packet, garbled the phase flags and could lock the duel
into an endless MSG_RETRY loop - the "start duel freezes" bug).
Every automatic answer is additionally retry-safe: a rejected auto /
dummy answer escalates (cancel once, then stop the duel with a
visible message) instead of re-sending the same rejected response
forever, and SELECT_SUM prompts are solved with an exact subset-sum
search (the core validates an exact level match).

## 5. What comes next

- Networking (the Host / Join tabs become live: rooms, real opponents)
- Dedicated UI for the remaining advanced prompts (counter
  distribution, sorts, race / attribute / card declarations -
  tribute / material selection already landed: R29 pick flow, R30
  multi-round release flow)
- Opponent AI beyond the practice dummy
- Replays / match handling (side deck between games)

Round 27 notes: option / yes-no prompts and select headers now read
their decoded texts (the card string tables from the cdb + the bundled
strings.conf - the "Effect description strings" backlog item above is
done); the card database ships as the current ProjectIgnis/BabelCDB
distribution and every deck in the duel config is fed to the engine
(self-mode second decks keep their identities).
