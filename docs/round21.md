# Round 21 - analyzer clean + the screenshot field layout

## What was reported after round 20

1. The Godot 4.6 editor (treat-warnings-as-errors on) blocked
   `duel_view_3d.gd` with 11 GDScript analyzer errors:
   - lines 884/885/889/890: "Cannot infer the type of local / depth /
     ndc_x / ndc_y variable because the value doesn't have a set type"
     (the camera-fit guard loop multiplied a Transform3D by an untyped
     array element)
   - lines 419/452/485/570/637/663/674: "The variable type is being
     inferred from a Variant value, so it will be typed as Variant"
     (bare `_views.get(card)` / a bare dictionary-literal `.get()`)
2. The field should look like the reference screenshot (hand cards /
   field cards / phase buttons / field zones layout): per-SIDE zone
   outlines (opponent RED, you SALMON/PINK), a flat medium-gray mat,
   and one centered row of blue phase pills with the label INSIDE.

## Analyzer fixes (all 11, verified against the reported line set)

- `var view: DuelCardView = _views.get(card)` in `animate_draw`,
  `animate_move`, `refresh_card`, `_mark_pile`, `play_shuffle_wiggle`;
  `var host_view: DuelCardView = _views.get(card)` in `_sync_overlays`
  (Dictionary.get() returns Variant - the type is now explicit).
- `var pile_name: String = {...}.get(loc, "?")` in
  `_update_pile_badges` (also renamed from `name`, which shadowed
  Node.name).
- The camera-fit guard loop in `_fit_distance` now uses a TYPED
  `Array[Vector3]` guard list and `for g: Vector3 in guards`, with
  explicit `var local: Vector3`, `var depth: float`,
  `var ndc_x: float`, `var ndc_y: float` - the NDC fit math no longer
  flows through Variant values.

Whole-project audit for the same warning class
(`tools/variant_scan.py`): every remaining suspect is a false positive
(typed constructors `int()/str()`, `as` casts, or calls whose return
type Godot 4.4+ infers from the body) - no other script carries a real
INFERENCE_ON_VARIANT.

## The screenshot layout pass

- ZONE TINTS ARE PER SIDE now: every zone of the near team (yours)
  wears a SALMON/PINK outline, every zone of the far team (the
  opponent) a RED outline - exactly the reference screenshot's
  player-vs-opponent border colors (monster, spell, field AND pile
  zones all share their side's color).
- The mat palette went GRAY like the screenshot: a flat medium-gray
  backdrop behind a slightly lighter play mat, the center band a shade
  lighter still (the old dark navy + green mat is gone).
- The phase bar matches the screenshot pill row: order
  SP / DP / M1 / BP / M2 / EP, blue-tinted pills, the label rendered
  INSIDE the pill (white text with a dark navy outline), the whole bar
  exactly centered between the two fields. The three flow pills
  (SP / DP / M1) stay solid blue; BP / M2 / EP light up exactly when
  the engine allows the switch; the current phase is the lit one.

## What did NOT change

Everything from round 20 (cover-up face-down piles, the paced event
timeline, the action panel, the pile viewer with reasons, privacy
rules, pre-Pendulum-only formats, the reference camera) - this round
only removed the analyzer blockers and re-skinned the field/phase bar
to the reference screenshot.

## Verification list

1. The Godot 4.6 editor opens `duel_view_3d.gd` with ZERO errors /
   warnings-as-errors (the 11 reported lines included).
2. The duel scene runs: the field reads gray with RED far-side and
   SALMON near-side zone outlines; deck / extra piles show the card
   back cover; grave / banished show faces.
3. The phase bar sits centered between the fields as blue pills
   SP / DP / M1 / BP / M2 / EP with the text inside each pill; the
   current phase is lit; BP / M2 / EP click when the engine allows.
4. Hand cards still deal / billboard / lay out exactly like round 20.
