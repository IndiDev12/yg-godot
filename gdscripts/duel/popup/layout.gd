# popup/layout.gd
# The LAYOUT module of the duel popup (split out of duel_popup.gd,
# ZERO behavior change): the collapse-to-slim-bar flow (park at the
# view center, expand restores everything), the ROUND 45 centered
# placement (size to content, four deferred centering passes) and the
# appear fade-in. All state lives on the DuelPopup view - the module
# only carries behavior; cross-module and root calls route through
# the view's delegators.
class_name PopupLayout
extends RefCounted

var view: DuelPopup


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# COLLAPSE (park the popup as a slim bar at the view center)
# ============================================================

func _toggle_collapse() -> void:
				if not view.allow_collapse:
								return
				view._collapsed = not view._collapsed
				_apply_collapse()


func _apply_collapse() -> void:
				if view._chevron == null or view._collapse_bar == null:
								return
				if view._collapsed:
								# EVERYTHING hides except the slim bar - title, Pass, the
								# content (thumbnails included), note, footer
								view._title.visible = false
								view._pass_button.visible = false
								view._chevron.visible = false
								view._scroll.visible = false
								view._actions.visible = false
								view._note_box.visible = false
								view._footer.visible = false
								# ROUND 47: ALL card thumbnails hide at collapse - the
								# question-mode ART ROWS (the yes/no effect card) and the
								# title chip too, not just the scroll's strip
								for art_row in view._art_rows:
												if art_row != null and is_instance_valid(art_row):
																(art_row as Control).visible = false
								if view._title_chip != null and is_instance_valid(view._title_chip):
												view._title_chip.visible = false
								if view._bar_row != null:
												view._bar_row.visible = false
								view._collapse_title.text = _short_title()
								view._collapse_bar.visible = true
								view._collapse_title.visible = not view._collapse_title.text.is_empty()
								view.custom_minimum_size = Vector2(0, 0)
								view.reset_size()
								# ROUND 45: direct positioning (no anchor presets - the
								# popup keeps its default anchors and is placed by
								# position/size, exactly like _apply_placement)
								var pane_c := view.get_parent_control()
								if pane_c != null:
												view.position = (pane_c.size - view.size) * 0.5
								_shrink_deferred()
				else:
								# ROUND 44 FIX: expand restores EVERYTHING the collapse
								# hid - the old response popup's expand branch only
								# brought back the title / Pass / chevron, leaving the
								# content (all thumbnails!) and the confirm footer
								# hidden forever ("a popup when uncollapsed is hidding
								# all card thumbials and conformation button")
								view._title.visible = true
								view._collapse_bar.visible = false
								view._refresh_sub_panels()
								_apply_placement()


func _uncollapse() -> void:
				if view._collapsed:
								view._collapsed = false
								_apply_collapse()


## The reset_size + centering needs the children's minimum sizes
## to have propagated - run it once more a frame later.
func _shrink_deferred() -> void:
				var doit := func() -> void:
								if not view._collapsed or not is_instance_valid(view):
												return
								view.custom_minimum_size = Vector2(0, 0)
								view.reset_size()
								var pane_c := view.get_parent_control()
								if pane_c != null:
												view.position = (pane_c.size - view.size) * 0.5
				await view.get_tree().process_frame
				doit.call_deferred()


func _short_title() -> String:
				if view._title == null:
								return ""
				var t := view._title.text
				if t.length() > 26:
								return t.substr(0, 26) + "..."
				return t


# ============================================================
# PLACEMENT
# ============================================================

## ROUND 45: EVERY popup sits EXACTLY CENTERED in the view - the old
## smart positioning (top-center question slots, near-anchor
## card-list placement, hand-band avoidance) is fully RETIRED (the
## user's "should be all popups centered at the view..remove totally
## the smart positioning"). The popup sizes to its content (width and
## height both clamped to the pane; the scroll engages past the clamp)
## and then centers on the pane. Two deferred passes let the
## children's minimum sizes propagate before the final centering.
## ROUND 54: the thin board-pick bars (MODE_PICK_STATUS - the
## zone-picking bar, the attack-target pick status, the unselect bar)
## have their OWN placement family: they OVERLAY the 3D phase console
## (the console_anchor Callable projects its strip into the pane's
## space) and FOLLOW it on every view-dimension change (the owner:
## "make it overlay the 3d container of the phases buttons and follows
## it when changes in view dimensions, and apply same layout on any
## popups of selecting field cards and popups of selecting mosters for
## attacking"). No usable anchor -> the centered fallback.
func _apply_placement() -> void:
				if not view.visible:
								return
				var pane := view.get_parent_control()
				if pane == null:
								return
				view.custom_minimum_size = Vector2(0, 0)
				view.reset_size()
				_place_now(pane)
				_place_deferred(pane)


## ROUND 54: the live placement of one pass - the console-anchored bar
## placement when the popup is a board-pick bar with a usable anchor,
## the centered placement otherwise.
func _place_now(pane: Control) -> void:
				var r := _console_rect()
				if r != Rect2():
								_bar_over_rect(pane, r)
				else:
								_center_now(pane)


## The projected 3D phase-console rect (pane space) while a board-pick
## bar is open - empty when no anchor is wired / usable.
func _console_rect() -> Rect2:
				if view.mode != view.Mode.MODE_PICK_STATUS or not view.console_anchor.is_valid():
								return Rect2()
				var r: Rect2 = view.console_anchor.call()
				if r.size.x > 8.0 and r.size.y > 4.0:
								return r
				return Rect2()


## ROUND 58: the EXPANDED BAR WIDTH - the thin board-pick bars never
## hug their content (the ROUND 57 content-hugged bar left its
## clip-text labels at ~zero width - "picking field popup title and
## sub title invisible"): the bar spans a GENEROUS strip "expanded in
## width with padding" - the projected phase-console strip's own
## width x1.25, floored at 480 px, never past 72% of the pane - and
## the labels EXPAND-FILL it (size_flags_stretch_ratio 1.6 / 1.0 in
## the tscn) so the title / sub-title always render and only TRIM
## (ellipsis + hover tooltip) when a text outruns its share.
func _bar_expanded_width(pane: Control, console: Rect2) -> float:
				var max_w := pane.size.x - 48.0
				var w := clampf(console.size.x * 1.25, 480.0, pane.size.x * 0.72)
				if console == Rect2():
								w = clampf(pane.size.x * 0.46, 480.0, pane.size.x * 0.72)
				w = clampf(maxf(w, 480.0), 320.0, max_w)
				return w


## ROUND 54: the BAR-over-console placement - ROUND 58: the bar spans
## its EXPANDED width (never a content-hugged sliver - see
## _bar_expanded_width) and CENTERS on the console strip's projected
## rect (the bar overlays the 3D container of the phase buttons),
## clamped inside the pane. The height stays content-driven.
func _bar_over_rect(pane: Control, r: Rect2) -> void:
				var max_w := pane.size.x - 48.0
				var max_h := pane.size.y - 24.0
				view.custom_minimum_size = Vector2(0, 0)
				var want := view.get_combined_minimum_size()
				var w := clampf(maxf(_bar_expanded_width(pane, r), want.x), 320.0, max_w)
				var h := minf(maxf(want.y, 44.0), max_h)
				view.custom_minimum_size = Vector2(w, h)
				view.size = view.custom_minimum_size
				# ROUND 58: centered on the CONSOLE STRIP'S CENTER (the
				# projected center of the phases buttons' 3d box)
				var pos := r.get_center() - view.size * 0.5
				pos.x = clampf(pos.x, 10.0, maxf(pane.size.x - view.size.x - 10.0, 10.0))
				pos.y = clampf(pos.y, 8.0, maxf(pane.size.y - view.size.y - 8.0, 8.0))
				view.position = pos


## ROUND 54: re-anchor an open console-anchored bar (a pane resize or a
## perspective swing re-projected the console's strip).
func reanchor() -> void:
				if not view.visible or view.mode != view.Mode.MODE_PICK_STATUS:
								return
				_reanchor_deferred()


## ROUND 54: the pane's resized signal - an open bar follows the
## console through view-dimension changes.
func _on_pane_resized() -> void:
				if not view.visible or view.mode != view.Mode.MODE_PICK_STATUS:
								return
				_reanchor_deferred()


## One frame later (after the camera refit / the console re-projection
## of the same resize chain settled): re-run the placement pass.
func _reanchor_deferred() -> void:
				var doit := func() -> void:
								if is_instance_valid(view) and view.visible \
												and view.mode == view.Mode.MODE_PICK_STATUS:
												var pane := view.get_parent_control()
												if pane != null:
																view.custom_minimum_size = Vector2(0, 0)
																view.reset_size()
																_place_now(pane)
				doit.call_deferred()


## Sizes the popup to its (clamped) content and centers it on the pane.
## ROUND 47: the title stays UNWRAPPED so the popup expands HORIZONTALLY
## with it; only a title line wider than the pane wraps (last resort -
## the old WORD_SMART default grew tall popups for long yes/no questions,
## the owner's "its contents only determine the popup height").
## ROUND 48: every pass ZEROES the custom minimum BEFORE measuring - the
## previous pass's custom_minimum_size used to PIN the measurement (the
## natural min could never shrink below it), so a mode switch that
## REMOVED content (the place bar hiding the chrome, a yes/no after a
## tall select) kept the OLD height forever: "popup expanded in height,
## should be tightened where its contents only determine the popup
## height". With the zero-reset the deferred passes track the natural
## min as it settles and the popup ends at its CONTENT size.
## ROUND 58: the centered pass keeps the ROUND 45/48 content-sizing
## for the TALL popups (the select strip, the chains list, the question
## panels); a MODE_PICK_STATUS bar with NO usable console anchor still
## gets its EXPANDED width (the same generous strip), centered on the
## pane.
func _center_now(pane: Control) -> void:
				var max_w := pane.size.x - 48.0
				var max_h := pane.size.y - 24.0
				if view.mode == view.Mode.MODE_PICK_STATUS and view._bar_mode:
								view.custom_minimum_size = Vector2(0, 0)
								var want_b := view.get_combined_minimum_size()
								var wb := clampf(maxf(_bar_expanded_width(pane, Rect2()), want_b.x),
												320.0, max_w)
								var hb := minf(maxf(want_b.y, 44.0), max_h)
								view.custom_minimum_size = Vector2(wb, hb)
								view.size = view.custom_minimum_size
								view.position = (pane.size - view.size) * 0.5
								return
				if view._title != null and view._title.autowrap_mode != TextServer.AUTOWRAP_OFF:
								view._title.autowrap_mode = TextServer.AUTOWRAP_OFF
				view.custom_minimum_size = Vector2(0, 0)
				var want := view.get_combined_minimum_size()
				if want.x > max_w and view._title != null:
								view._title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
								want = view.get_combined_minimum_size()
				view.custom_minimum_size = Vector2(minf(want.x, max_w), minf(want.y, max_h))
				view.size = view.custom_minimum_size
				view.position = (pane.size - view.size) * 0.5


## One frame later (children laid out, textures sized): re-solve the
## content minimum, re-clamp and re-center. A second pass two frames
## in catches late minimum-size propagation (the round-45 report:
## the selection popup's inner content box rendering collapsed).
## ROUND 48: FOUR passes - a mode switch that hides chrome / frees
## content needs a couple of container-sort round trips before the
## natural minimum settles; two passes left the popup at the stale
## tall size (the place bar measured 263px for a 63px bar).
func _place_deferred(pane: Control) -> void:
				var last := Vector2(-1.0, -1.0)
				for _i in 4:
								await view.get_tree().process_frame
								if not is_instance_valid(view) or not view.visible \
																or pane != view.get_parent_control():
												return
								_place_now(pane)
								# the min settled (two identical measurements) - done
								if view.size == last:
												break
								last = view.size


# ============================================================
# FEEDBACK
# ============================================================

## popup_appear: fade-in (reference screen_vfx "popup_appear").
func _appear() -> void:
				view.modulate = Color(1, 1, 1, 0)
				var tw := view.create_tween()
				tw.tween_property(view, "modulate:a", 1.0, 0.12)
