# Using the Deck Editor

How to use every feature of the editor. For file locations, data sources
and settings keys see [configuration.md](configuration.md).

## 1. Layout overview

The window is divided by draggable splitter bars (custom-drawn, with hover
highlight and resize cursor):

```
+-----------+----------------------------------------------+
|           |  Deck toolbar (New Clear Save SaveAs Rename)  |
|  Card     |  Deck tabs / layout  [Main][Extra][Side]      |
|  preview  |  Deck grids (main / extra / side zone)        |
|  (left)   |------------------------------------------------
|           |  Search box (filters)                         |
|           |  Search results grid                          |
+-----------+----------------------------------------------+
|  Deck status bar: counters + sort + layout + Settings         |
|  Search status bar: result count + sort + ban list menu       |
+---------------------------------------------------------------+
```

- Drag the **vertical splitters** to resize the preview column, the deck
  panels and the search column. Children never shrink below their minimum
  sizes; drag positions survive window resizes.
- Splitters can be **locked**: Settings -> Panels -> "Lock panel splitters".
- The card preview grows with its column width (keeping the card aspect
  ratio) until it fills the whole preview pane; the name / description
  stay visible below it.

## 2. Deck editing

- **Deck selector** (top left dropdown): lists every `.ydk` deck in the
  deck folder (see [configuration.md](configuration.md)). Selecting a deck
  loads it.
- **New / Clear**: empty the current deck (no confirmation - Clear also
  resets the deck selector to the placeholder).
- **Save / Save As / Rename**: writes `.ydk` files (YGOPRO format) to the
  deck folder. Save As and Rename ask for a name with a themed modal;
  overwriting an existing name asks for confirmation.
- **Zones**: Main deck (max 60), Extra deck (max 15, fusion / synchro /
  xyz / link monsters go here automatically), Side deck (max 15).
  Deck rules (ban list limits + 3-copy rule) are enforced while adding.
- **Deck tabs / layout modes**: the deck area can show tabs
  (Main / Extra / Side), or several zones side by side - pick a layout
  from the dropdown in the deck status bar. The choice persists.
- **Deck cards**: left click a search result to add it (auto-zones to
  main or extra by card type); right click adds straight to the side
  deck. In the deck grids, click a card to remove one copy (hold **Shift**
  to remove ALL copies of that card). Cards that can no
  longer be added (limit reached) are darkened in the search results.
- **Counters**: the deck status bar shows live counts per zone plus type
  badges (Effect / Normal / Ritual / Fusion / ... Spell / Trap) and a
  type distribution bar chart; the search status bar shows the result
  count.
- **Sorting**: the deck and the search results have independent sort
  controls (key + ascending / descending) in their status bars.

## 3. Card search

The search box filters the whole card database live (results update on
every change while the master "search" toggle at its top is enabled).

### Text search
Type any text; combine the tri-state toggles:
- **Name** `+` = name must contain the text, `-` = must NOT contain it
- **Description** same idea for the card text

### Card type
- Check **Monster / Spell / Trap** to include those card groups (the tab
  strip below switches the visible filter panel).
- Monster tab: attribute, type (normal / effect / ...), subtypes
  (tuner / toon / spirit / ... with "in one card" mode), race, level /
  rank / link rating, pendulum scale, ATK, DEF, link arrows.
- Spell / Trap tabs: spell / trap properties (continuous, quick-play,
  counter, ...).

### Ban list filter
- Select the active ban list once via the **ban list menu** (funnel icon)
  in the deck or search status bar.
- Then use the tri-state buttons **Banned / Limited / Semi-Limited**:
  `+` = only cards with that status, `-` = hide cards with that status.
- The filter is applied in memory (instant, no freezing).

### OCG / TCG filter
Tri-state buttons for OCG / TCG / pre-release / anime availability.

### Folds
Filter groups are foldable - collapse what you don't use.

## 4. Search box modes

The search box has two modes (Settings -> "Search box mode"):

- **Panel (docked)** (default): the filters live in the left column above
  the results.
- **Popup (separated window)**: the docked box is hidden and replaced by
  a wide **"Card Search"** button in its place. Clicking it opens a
  borderless themed window containing a synced copy of the whole filter
  panel inside a vertical scroll.
  - The popup window is **dragged by its header** ("Card Search" title
    bar).
  - The **Close** button inside the header hides the window; the
    "Card Search" button re-opens it with all filters kept.
  - Filters changed in the popup are mirrored into the docked box, so
    switching back to panel mode keeps everything.
  - The button label trims itself with an ellipsis when the column gets
    narrow.

## 5. Card preview

- **Hover** any card (search results or deck) to preview it.
- The preview plays a **flip reveal animation**: it starts face-down on
  the card back cover and flips over to reveal the card face. Hovering a
  new card while a flip is running restarts the animation from the first
  frame.
- **Badges** next to the card show level / rank, pendulum scale, link
  arrows (active ones highlighted), attribute, monster race and spell /
  trap type.
- The **name header** is tinted by card type (fusion purple, synchro
  white, ...); the Egyptian god cards get their own colors and effects.
- **ATK / DEF** row for monsters; "?" for unknown values.
- **Description**: scroll it with the mouse wheel, or click it and use
  Up / Down / PageUp / PageDown / Home / End. A bright focus frame shows
  while it is focused.
- Sizes (text font size, icons / numbers scale) are adjustable in
  Settings -> "UI sizes".

## 6. Keyboard navigation

Every region (deck grids, search results, description) is focusable and
draws a bright frame while focused:

- **Arrows** walk the cards; at the grid edges the grid scrolls along and
  focus follows. When a grid cannot scroll further the arrows leave the
  grid so focus flows to the neighboring region.
- **PageUp / PageDown / Home / End** scroll the focused grid.
- **Mouse wheel** scrolls grids and the description.

## 7. Settings

Open with the **Settings** button in the deck status bar:

| Section        | Options                                                        |
|----------------|----------------------------------------------------------------|
| Theme          | UI theme (see [themes.md](themes.md))                          |
| Wallpaper      | Background + Dim slider (see [wallpapers.md](wallpapers.md))   |
| Audio          | Background music on / off, track, volume; interface sounds on / off, volume |
| Search box mode| Panel (docked) or Popup (separated window)                     |
| Panels         | Lock panel splitters                                           |
| UI sizes       | Preview text font size, preview icons / numbers scale, card thumbnail scale |
| Images         | Card images folder picker (header "Images" button)             |

All settings persist between sessions (see [configuration.md](configuration.md)
for the stored keys). Regenerated lists (themes, wallpapers, music tracks)
pick up files dropped into their folders while the editor runs as soon as
the dialog is reopened.

## 8. Card images

Card pictures are loaded from the configured **pics folder** as
`<card id>.jpg` (or `.png`). Thumbnails load asynchronously in the
background; missing pictures show the card back cover from the theme
(`textures/card_covers/cover.jpg`). Change the folder via the header
**Images** button - the cache resets automatically.
