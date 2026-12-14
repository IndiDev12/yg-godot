@tool
class_name CustomSplitContainer
extends Container

## Horizontal multi-splitter container (Godot 4.6 port of a Godot 3.x
## custom splitter with better visuals than the built-in SplitContainer).
##
## - Lays its VISIBLE children out side by side, full height.
## - Colored splitter bars between them (hover highlight + H-resize cursor).
## - Bars are draggable; children never shrink below their minimum sizes.
## - Drag positions survive window resizes (stored width ratios).
## - Children added / removed / hidden at runtime re-flow automatically.
##
## Replaces the two built-in HSplitContainers of the deck editor; the
## "Lock panel splitters" setting disables dragging by setting this
## container's mouse_filter to MOUSE_FILTER_IGNORE.

signal splitter_dragged(index: int)

## Visual + grab thickness of the splitter bars in pixels.
@export var splitter_thickness: int = 6:
		set(value):
				splitter_thickness = maxi(1, value)
				queue_sort()
				queue_redraw()

@export var splitter_color_normal: Color = Color(0.45, 0.45, 0.45, 0.85):
		set(value):
				splitter_color_normal = value
				queue_redraw()

@export var splitter_color_hover: Color = Color(0.78, 1.0, 0.25, 0.95):
		set(value):
				splitter_color_hover = value
				queue_redraw()

## Extra grab area around the drawn bar, so thin bars stay easy to grab.
@export var splitter_grab_padding: int = 3:
		set(value):
				splitter_grab_padding = maxi(0, value)

var _hovered_splitter: int = -1
var _dragging_splitter: int = -1
var _drag_start_x: float = 0.0
var _drag_start_widths: Array[float] = []

# layout state: ratios (per visible child, sum 1) survive resizes; widths
# are recomputed from them on every sort
var _ratios: Array[float] = []
var _widths: Array[float] = []
var _visible_cache: Array[Control] = []


func _ready() -> void:
		child_entered_tree.connect(_on_children_changed)
		child_exiting_tree.connect(_on_children_changed)
		mouse_exited.connect(_on_mouse_exited)
		_connect_children_signals()
		queue_sort()


func _on_children_changed(_node: Node = null) -> void:
		_connect_children_signals()
		_ratios.clear()
		queue_sort()


func _connect_children_signals() -> void:
		for child in get_children():
				if child is Control:
						var c := child as Control
						# visibility flips re-flow the whole row (hidden children are
						# skipped, the rest share the space)
						if not c.visibility_changed.is_connected(_on_children_changed):
								c.visibility_changed.connect(_on_children_changed)


func _on_mouse_exited() -> void:
		if _hovered_splitter != -1:
				_hovered_splitter = -1
				queue_redraw()


func _notification(what: int) -> void:
		# NOTE: in Godot 4.6 the script virtual _sort_children() is never
		# dispatched for script-defined containers - the layout hook is the
		# NOTIFICATION_SORT_CHILDREN notification (queued by queue_sort(),
		# which fires automatically on child add / minimum size changes and
		# on our own resize hook below)
		if what == NOTIFICATION_SORT_CHILDREN:
				_sort_visible_children()
		elif what == NOTIFICATION_RESIZED:
				queue_redraw()
				queue_sort()
		elif what == NOTIFICATION_VISIBILITY_CHANGED:
				queue_sort()


# ============================================================
# LAYOUT
# ============================================================

func _sort_visible_children() -> void:
		_visible_cache = _get_visible_children()
		var n := _visible_cache.size()
		if n == 0:
				queue_redraw()
				return
		if n == 1:
				_widths = [_visible_cache[0].get_combined_minimum_size().x]
				_apply_widths()
				return

		# while the user is dragging, the widths under the cursor are the
		# truth: re-sorting (e.g. because the preview card's minimum height
		# changed while the column resizes) must NOT snap the bars back to
		# the stored ratios
		if _dragging_splitter >= 0 and _widths.size() == n:
				_apply_widths()
				return

		# default distribution: the children's horizontal stretch ratios
		# (unset = 1 = equal share); the user's drags override them
		if _ratios.size() != n:
				_ratios.clear()
				for i in n:
						_ratios.append(maxf(0.1, _visible_cache[i].size_flags_stretch_ratio))

		var total_splitters := float((n - 1) * splitter_thickness)
		var available := maxf(0.0, size.x - total_splitters)

		# distribute the available width by ratio while enforcing every child's
		# minimum width (children whose share is too small get pinned to their
		# minimum first, the rest re-share the remainder)
		_widths.resize(n)
		_widths.fill(0.0)
		var open := {}
		for i in n:
				open[i] = true
		var remaining := available
		while not open.is_empty():
				var ratio_sum := 0.0
				for key in open.keys():
						ratio_sum += _ratios[int(key)]
				if ratio_sum <= 0.0:
						break
				var pinned := false
				for key in open.keys():
						var i := int(key)
						var wanted := remaining * (_ratios[i] / ratio_sum)
						var min_w := _visible_cache[i].get_combined_minimum_size().x
						if wanted <= min_w + 0.5:
								_widths[i] = min_w
								remaining = maxf(0.0, remaining - min_w)
								open.erase(i)
								pinned = true
								break
				if pinned:
						continue
				# every remaining child fits: share proportionally, done
				var sum_left := 0.0
				for key in open.keys():
						sum_left += _ratios[int(key)]
				for key in open.keys():
						var i := int(key)
						_widths[i] = remaining * (_ratios[i] / sum_left)
				break

		_apply_widths()


## Positions the visible children according to _widths and redraws the bars.
func _apply_widths() -> void:
		var x := 0.0
		for i in _visible_cache.size():
				fit_child_in_rect(_visible_cache[i],
												Rect2(Vector2(x, 0.0), Vector2(_widths[i], size.y)))
				x += _widths[i] + float(splitter_thickness)
		queue_redraw()


func _get_minimum_size() -> Vector2:
		var kids := _get_visible_children()
		if kids.is_empty():
				return Vector2.ZERO
		var total_w := 0.0
		var max_h := 0.0
		for child in kids:
				var child_min := child.get_combined_minimum_size()
				total_w += child_min.x
				max_h = maxf(max_h, child_min.y)
		total_w += float((kids.size() - 1) * splitter_thickness)
		return Vector2(total_w, max_h)


func _get_visible_children() -> Array[Control]:
		var shown: Array[Control] = []
		for child in get_children():
				if child is Control and (child as Control).visible:
						shown.append(child)
		return shown


# ============================================================
# DRAWING
# ============================================================

func _draw() -> void:
		var drawn := _visibles_for_draw()
		for i in range(1, drawn.size()):
				var left_child := drawn[i - 1]
				var splitter_x := left_child.position.x + left_child.size.x
				var color := splitter_color_normal
				if i - 1 == _hovered_splitter:
						color = splitter_color_hover
				draw_rect(Rect2(splitter_x, 0.0, float(splitter_thickness), size.y), color)


func _visibles_for_draw() -> Array[Control]:
		if not _visible_cache.is_empty():
				return _visible_cache
		return _get_visible_children()


# ============================================================
# MOUSE: hover highlight + dragging
# ============================================================

func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
				if event.pressed:
						_dragging_splitter = _splitter_index_at(event.position.x)
						if _dragging_splitter >= 0:
								_drag_start_x = event.position.x
								_drag_start_widths = _widths.duplicate()
								accept_event()
				elif _dragging_splitter >= 0:
						_dragging_splitter = -1
						_store_ratios_from_widths()
						splitter_dragged.emit(-1)
						accept_event()
		elif event is InputEventMouseMotion:
				if _dragging_splitter == -1:
						var idx := _splitter_index_at(event.position.x)
						if idx != _hovered_splitter:
								_hovered_splitter = idx
								mouse_default_cursor_shape = Control.CURSOR_HSIZE if idx >= 0 else Control.CURSOR_ARROW
								queue_redraw()
				else:
						_drag_to(event.position.x)
						accept_event()


func _splitter_index_at(x_pos: float) -> int:
		var drawn := _visibles_for_draw()
		for i in range(1, drawn.size()):
				var bar_center := drawn[i].position.x - float(splitter_thickness) * 0.5
				var tolerance := float(splitter_thickness) * 0.5 + float(splitter_grab_padding)
				if absf(x_pos - bar_center) <= tolerance:
						return i - 1
		return -1


func _drag_to(x_pos: float) -> void:
		var i := _dragging_splitter
		if i < 0 or i + 1 >= _visible_cache.size() or _drag_start_widths.size() != _visible_cache.size():
				return
		var delta := x_pos - _drag_start_x
		var left_child := _visible_cache[i]
		var right_child := _visible_cache[i + 1]
		var pair_total := _drag_start_widths[i] + _drag_start_widths[i + 1]
		var left_min := left_child.get_combined_minimum_size().x
		var right_min := right_child.get_combined_minimum_size().x

		var new_left := clampf(_drag_start_widths[i] + delta, left_min, pair_total - right_min)
		var new_right := pair_total - new_left
		if is_equal_approx(_widths[i], new_left):
				return
		_widths[i] = new_left
		_widths[i + 1] = new_right
		_apply_widths()
		# keep the ratios in sync continuously so an interleaved re-sort
		# (minimum size changes while dragging) also honors the drag
		_store_ratios_from_widths()
		splitter_dragged.emit(i)


## After a drag the widths become the new ratios, so a later window resize
## keeps the user's chosen proportions instead of resetting to equal.
func _store_ratios_from_widths() -> void:
		if _widths.is_empty():
				return
		var total := 0.0
		for w in _widths:
				total += w
		if total <= 0.0:
				return
		_ratios.clear()
		for w in _widths:
				_ratios.append(w / total)
