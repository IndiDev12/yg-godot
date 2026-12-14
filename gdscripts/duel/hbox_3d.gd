# hbox_3d.gd
#
# ROUND 36 - the custom 3D "HBoxContainer" (the user's request): a row of
# 3D children laid out left-to-right along the node's LOCAL +X axis,
# CENTERED on the node's origin, each child kept `separation` (an
# EDGE-TO-EDGE distance) from its neighbor.
#
# Every child declares its layout width through the "box_width" node META
# (a float; 1.0 when absent). The row NEVER expands the separation -
# `separation` is the MAXIMUM gap, exactly like an HBox of controls holds
# its separation: a row that would run past `max_width` COMPRESSES
# instead (the gap may go negative = neighbors overlap), never growing
# wider than the bound.
#
# ROUND 37 - TRUE centering: the row is laid out from -total/2 where
# total = widths + gaps, so the ROW'S CENTER sits exactly on the
# container's origin at EVERY separation value (the old layout started
# at -sum_widths/2, which left the row off-center by (n-1)*gap/2 - the
# 6-pill phase console read 0.375 right of the middle monster zone, and
# the hand row drifted sideways while it compressed in realtime).
#
# relayout() only writes each child's LOCAL X - a child's y / z stay
# whatever they were, so the container can sit anywhere in the scene and
# can MOVE freely (the near hand row rides the camera by moving the whole
# container - see duel_view_3d.gd).
#
# Used by:
#   - the PHASE CONSOLE: the pill row that sits in the strip between the
#     two players' fields (textured billboard Sprite3D buttons)
#   - both HAND ROWS: one slot marker per card; the card views read the
#     solved X positions (the row is centered, gap-capped and compresses
#     against the row's width bound exactly like an HBox)
class_name HBox3D
extends Node3D

## The MAXIMUM edge-to-edge separation between children (the row never
## grows wider than this gap; it only compresses below it).
@export var separation := 0.10:
        set(value):
                separation = maxf(0.0, value)
                relayout()

## The row's width cap (0 = unbounded). A row whose natural width would
## exceed it compresses its separation (down past zero = overlap).
@export var max_width := 0.0:
        set(value):
                max_width = maxf(0.0, value)
                relayout()


func _ready() -> void:
        relayout()


## Solves the row: positions every child's local X so the row's CENTER
## sits exactly on the container's origin WHATEVER the solved separation
## (ROUND 37 - see the header). Only X is written - y / z are the
## child's own.
func relayout() -> void:
        var kids: Array[Node] = []
        for child in get_children():
                if child is Node3D and is_instance_valid(child):
                        kids.append(child)
        var n := kids.size()
        if n == 0:
                return
        var widths: Array[float] = []
        var sum_w := 0.0
        for k in kids:
                var w := _box_width_of(k)
                widths.append(w)
                sum_w += w
        var sep := separation
        if n > 1 and max_width > 0.0:
                var total := sum_w + (n - 1) * sep
                if total > max_width:
                        sep = (max_width - sum_w) / float(n - 1)
        # ROUND 37: center on the FULL row width (cards + gaps) - the row
        # center stays on the origin at every separation, compressed or not
        var total_w := sum_w + (n - 1) * sep
        var x := -total_w * 0.5
        for i in n:
                var k := kids[i] as Node3D
                k.position.x = x + widths[i] * 0.5
                x += widths[i] + sep


## The solved total width of the row (0 when empty) - for callers that
## need to know how wide the row ended up after any compression.
func layout_width() -> float:
        var kids: Array[Node] = []
        for child in get_children():
                if child is Node3D and is_instance_valid(child):
                        kids.append(child)
        var n := kids.size()
        if n == 0:
                return 0.0
        var sum_w := 0.0
        for k in kids:
                sum_w += _box_width_of(k)
        var sep := separation
        if n > 1 and max_width > 0.0:
                var total := sum_w + (n - 1) * sep
                if total > max_width:
                        sep = (max_width - sum_w) / float(n - 1)
        return sum_w + (n - 1) * sep


func _box_width_of(child: Node) -> float:
        # has_meta first: Godot 4's get_meta warns even WITH a default
        # when the key is missing
        if child.has_meta("box_width"):
                var v = child.get_meta("box_width")
                if v is float or v is int:
                        return float(v)
        return 1.0
