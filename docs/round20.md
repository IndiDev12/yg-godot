# Round 20 - the reference rebuild: card backs, the duel FLOW, the
# phase bar, action icons, pile reasons + pre-Pendulum only

## What was reported after round 19

1. Card backs were still black: decks / extra piles showed the dark
   body slab, not the card cover texture.
2. Still no visible phase buttons (the 3D strip between the fields
   did not read as established).
3. The dueling system felt broken / rigid: cards appeared in the hand
   directly ("rigid scene") with no standby/draw/main flow, no draw
   animation; hidden information leaked (hovering showed cards that
   should be private); only the top card of a pile should react.
4. The extra monster zone should go; only pre-Pendulum rule formats
   should be offered (testing the duel mechanics).
5. The overall field view should match the old reference project
   (`duel_fieldv2026.tscn` - camera angle, composition).
6. Pile context should not LIST cards: a "View" action, then a popup
   with a horizontal scroll of cards, grave / banished entries
   showing WHY each card got there (destroyed by battle / effect,
   sent, ...).
7. A panel at the bottom of the 3D view conflicted visually with the
   hand cards.
8. Deck shuffling did not work.
9. Hand cards should face the view / camera (billboard), laid out
   like an HBox of controls.

## Card backs: face-down cards lie COVER-UP

The root cause of the black backs: the face-down pose only ROLLED the
card PI around its own normal (`rot.z += PI`), which leaves the
front/back normals pointing the same way - the cover still faced the
TABLE and the visible top side was the dark body slab (the front quad
was merely hidden). Now:

- `face_up_rotation(yaw)` - flat, ART up (front normal -> sky)
- `face_down_rotation(yaw)` - flat, COVER up (back normal -> sky):
  set cards AND the deck / extra piles (hidden information - never
  the art)
- grave / banished piles: art up (public zones)
- defense positions rotate 90 degrees in the table plane, each
  player's cards read from their own side
- hand cards keep the round-19 per-frame billboard projection toward
  the camera; hidden hands show the COVER to the camera

## The duel FLOW: the event timeline

`duel_scene.gd` now plays every parsed engine event back through a
timeline IN ORDER, with small per-event holds, and the prompt UI only
presents once the playback drained:

- **Turn changes** - the big "YOUR TURN" / "OPPONENT'S TURN" banner
  (blue / red color flashes - the reference `turn_change`)
- **Phase changes** - the phase-name banner zooming in (the reference
  `phase_change`)
- **Draws** - card after card deals from the deck pile top into the
  hand (staggered flight tweens; the drawn cards SPAWN at the deck
  top, so the deal reads as a deal)
- **Moves** - arcs from the SOURCE slot to the destination (mill,
  tribute, grave, banish ...); new cards spawn at their source
- summons reveal + VFX, attacks lunge, LP bars animate - all paced

## The phase button bar (always visible, between the fields)

The 3D billboard strip is replaced by a 2D bar exactly between the
two players' fields (the reference `phase_buttons_bg`): DP / SP /
M1 / BP / M2 / EP buttons with the reference project's phase-button
textures. The CURRENT phase is lit; BP / M2 / EP are clickable
exactly when the live engine prompt allows the switch (they answer
the core's real to-battle / to-m2 / to-end commands), the rest of
the time they show the flow dimmed. B / M / E keyboard shortcuts
kept.

## The card action panel (the reference hover_on)

Clicking a card opens the reference `hover_on`-style panel AT the
card: a row of ACTION ICON buttons (the reference project's
s.png / sp.png / activate.png / set.png / def_set.png icons) -
normal summon, special summon, activate, set, defense set, attack,
view - only the actions the engine currently allows, plus the card's
framed image (the reference card frame). Popup_appear animation on
open (fade + settle).

## Piles: View + Shuffle + reasons

- Pile menus (tile click or top-card click) offer **View ...** plus
  **Shuffle Deck** for your own deck during your Main Phase (engine
  command 8; the pile wiggles on `MSG_SHUFFLE_DECK`).
- The pile viewer is ONE popup with a HORIZONTAL scrolling row of
  card images. Grave / banished entries show WHY the card got there,
  decoded from the `MSG_MOVE` reason bitmask (destroyed by battle /
  destroyed by effect, discarded, sent as cost, tributed, used as
  material ...). Decks show covers only; your own extra deck shows
  its faces.

## Privacy + pile interactivity

- Hidden cards never preview on hover (face-down set cards, the
  opponent's hand).
- Only the TOP card of every pile is hoverable / clickable (buried
  cards are fully passive); deck tops never preview even for their
  owner.
- Pile tiles carry their name + a live COUNT badge.

## Pre-Pendulum only + the reference view

- The setup offers GOAT (default) / MR1 / MR3 only - the field is
  the classic 5 monster / 5 spell zone layout, NO extra monster
  zones, no pendulum zones.
- The camera matches the reference project: fov 45, ~53 degrees
  down, look target biased toward the near player - the distance
  re-fits ITERATIVELY so the whole field (far edge, both pile rows
  and the near hand) always stays inside the view at any pane
  aspect.
- The prompt bar moved to the TOP of the view (right under the
  status line) - the bottom belongs to the hand cards.

## New assets + files

- `assets/themes/default/textures/duel_vfx/` - the reference
  project's action icons (s / sp / activate / set / def_set, with
  hover + pressed states), attack / view icons, pile icons, phase
  button states (4), the zone frames + card frame (see its `_.md`).
- `gdscripts/duel/duel_card_action_panel.gd`,
  `duel_pile_viewer.gd`, `duel_banner_vfx.gd` (new).
- `tests/test_duel_scene.gd` adapted: waits for the PRESENTED idle
  prompt (the paced timeline), drives the ACTION PANEL, waits for
  the presented zone prompt.
