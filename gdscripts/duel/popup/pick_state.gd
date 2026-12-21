# popup/pick_state.gd
# The PICK STATE module of the duel popup (split out of
# duel_popup.gd, ZERO behavior change): the SELECT-mode mirror of the
# 3D board picks, the per-mode click routing (SELECT toggle /
# ACTIVATE one-click answer / UNSELECT per-round answer), the CHAINS
# pick state and its chrome, the per-mode footer chrome refreshes and
# the shared confirm-button handler. All state lives on the DuelPopup
# view - the module only carries behavior; cross-module and root
# calls route through the view's delegators.
class_name PopupPickState
extends RefCounted

var view: DuelPopup


func _init(v: DuelPopup) -> void:
				view = v


# ============================================================
# PICK STATE
# ============================================================

## SELECT mode: force an entry's picked state (the 3D board click
## toggled it - the popup mirrors).
func set_entry_selected(index: int, selected: bool) -> void:
				if not view._select_mode:
								return
				if selected:
								view._selected[index] = true
				else:
								view._selected.erase(index)
				_refresh_entry(index)
				_refresh_select_chrome()


func selected_indices() -> Array:
				var out: Array = []
				for k in view._selected:
								out.append(int(k))
				out.sort()
				return out


func _toggle(index: int) -> void:
				if view._unselect_mode:
								# one card per round: the click IS the answer (pick or
								# un-pick) - the engine re-asks with updated lists
								view.unselect_entry_picked.emit(index)
								view._close()
								return
				if view._activate_mode:
								# ONE pick IS the confirmation - the answer carries the
								# entry's CHAIN INDEX into the live prompt's chains list.
								# ROUND 65: an entry tagged kind="spsummon" answers the
								# SPSUMMONABLE list instead (the pile summon pick)
								if index >= 0 and index < view._activate_entries.size():
												var entry: Dictionary = view._activate_entries[index]
												view._activated_index = index
												if str(entry.get("kind", "activate")) == "spsummon":
																view.summon_confirmed.emit(int(entry.get("summon_index", index)))
												else:
																view.activation_confirmed.emit(int(entry.get("chain_index", index)))
												view._close()
								return
				if not view._select_mode:
								return
				if view._selected.has(index):
								view._selected.erase(index)
								view.selection_toggled.emit(index, false)
				else:
								if view._selected.size() >= view._sel_max:
												return
								view._selected[index] = true
								view.selection_toggled.emit(index, true)
				_refresh_entry(index)
				_refresh_select_chrome()
				if view._selected.size() == view._sel_max and view._sel_max == view._sel_min:
								# exact fill auto-confirms (same rule as the 3D flow)
								view.selection_confirmed.emit()
								view._close()


## The CHAINS list's pick state - a row click SELECTS the effect (gold
## frame + PICKED mark, the footer's Confirm enables); a SECOND click
## on the selected row (or Confirm) activates it.
func _pick_chain(index: int) -> void:
				if view._chain_pick == index:
								view.option_picked.emit(view._chain_pick)
								view._close()
								return
				view._chain_pick = index
				_refresh_chain_chrome()


func _refresh_chain_chrome() -> void:
				# ROUND 49: the chains entries live in the STRIP (_row) now - the
				# pick state reads the strip holders (the round-48 list is gone)
				var n := view._row.get_child_count()
				for i in n:
								var row := view._row.get_child(i)
								var frame := row.get_meta("sel_frame", null) as Control
								if frame != null:
												frame.visible = i == view._chain_pick
								var mark := row.get_meta("sel_mark", null) as Control
								if mark != null:
												mark.visible = i == view._chain_pick
				view._confirm_btn.disabled = view._chain_pick < 0
				if view._chain_pick >= 0:
								view._count_lbl.text = "Effect picked - Confirm activates it"
				else:
								view._count_lbl.text = "Pick a card, then Confirm"


func _refresh_activate_chrome() -> void:
				if not view._activate_mode:
								return
				view._count_lbl.text = "%d picked - Confirm activates it" \
												% (1 if view._activated_index >= 0 else 0)
				view._confirm_btn.disabled = view._activated_index < 0


func _refresh_select_chrome() -> void:
				if not view._select_mode:
								return
				view._count_lbl.text = "%d / %d picked (need %d)" % [view._selected.size(), view._sel_max, view._sel_min]
				view._confirm_btn.disabled = view._selected.size() < view._sel_min


func _refresh_entry(index: int) -> void:
				var holder := view._holders.get(index) as Control
				if holder == null:
								return
				var sel := view._selected.has(index) \
												or (view._activate_mode and view._activated_index == index)
				var frame := holder.get_meta("sel_frame", null) as Control
				if frame != null:
								frame.visible = sel
				var mark := holder.get_meta("sel_mark", null) as Control
				if mark != null:
								mark.visible = sel


## The shared confirm button: one handler routes every mode's answer.
func _on_confirm_pressed() -> void:
				if view._unselect_mode:
								view.unselect_finished.emit()
				elif view._activate_mode:
								# normally the pick already auto-confirmed - this is the
								# explicit / keyboard path
								if view._activated_index >= 0 and view._activated_index < view._activate_entries.size():
												var e: Dictionary = view._activate_entries[view._activated_index]
												if str(e.get("kind", "activate")) == "spsummon":
																view.summon_confirmed.emit(int(e.get("summon_index", view._activated_index)))
												else:
																view.activation_confirmed.emit(int(e.get("chain_index", view._activated_index)))
				elif view.mode == view.Mode.MODE_CHAINS:
								if view._chain_pick >= 0:
												view.option_picked.emit(view._chain_pick)
				elif view._select_mode:
								view.selection_confirmed.emit()
				view._close()
