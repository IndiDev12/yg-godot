# messages/parse.gd
# PARSE section of DuelMessages, split out 1:1 (see DuelMessages.gd):
# splits the core's process buffer into length-prefixed packets and
# dispatches every MSG_* type through _parse_one. Static namespace -
# external call sites stay on DuelMessages.parse().
class_name MessagesParse
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

# ============================================================
# PARSE
# ============================================================

## Splits the process buffer into fully parsed event Dictionaries.
## Unknown / not-yet-mapped messages are returned as {id, size, name}
## without a payload - the driver decides how to treat them.
static func parse(buffer: PackedByteArray) -> Array[Dictionary]:
		var events: Array[Dictionary] = []
		var r := DuelMessages.Reader.new(buffer)
		while r.remaining() >= 4:
				var size := r.u32()
				if size < 1 or r.remaining() < size:
						push_warning("[DuelMessages] malformed packet (size %d, %d bytes left)" % [size, r.remaining()])
						break
				var msg := DuelMessages.Reader.new(buffer, r.pos)
				r.pos += size
				var event := _parse_one(msg, size)
				if msg.truncated:
						push_warning("[DuelMessages] %s packet truncated at %d/%d bytes - "
										% [str(event.get("name", "message")) if event != null else "?",
												msg.pos, msg.buf.size()]
										+ "event data may be incomplete")
				if event != null:
						events.append(event)
		return events


static func _parse_one(r: DuelMessages.Reader, size: int) -> Dictionary:
		var id := r.u8()
		var d := {"id": id, "name": C.MSG_NAMES.get(id, "MSG_%d" % id)}
		match id:
				C.MSG_RETRY, C.MSG_WAITING, C.MSG_SUMMONED, C.MSG_SPSUMMONED, \
				C.MSG_FLIPSUMMONED, C.MSG_CHAIN_END, C.MSG_CHAIN_SOLVING, \
				C.MSG_ATTACK_DISABLED, C.MSG_DAMAGE_STEP_START, \
				C.MSG_DAMAGE_STEP_END, C.MSG_REVERSE_DECK, C.MSG_START:
						pass
				C.MSG_HINT:
						d["hint_type"] = r.u8()
						d["player"] = r.u8()
						d["value"] = r.u64()
				C.MSG_NEW_TURN:
						d["player"] = r.u8()
				C.MSG_NEW_PHASE:
						d["phase"] = r.u16()
				C.MSG_DRAW:
						d["player"] = r.u8()
						d["cards"] = DuelMessages._draw_list(r)
				C.MSG_MOVE:
						d["code"] = r.u32()
						d["from"] = r.loc_info()
						d["to"] = r.loc_info()
						d["reason"] = r.u32()
				C.MSG_POS_CHANGE:
						d["code"] = r.u32()
						d["con"] = r.u8()
						d["loc"] = r.u8()
						d["seq"] = r.u8()
						d["prev_pos"] = r.u8()
						d["pos"] = r.u8()
				C.MSG_SET:
						d["code"] = r.u32()
						d.merge(DuelMessages._strip_loc(r.loc_info()))
				C.MSG_SWAP:
						d["code1"] = r.u32()
						d["card1"] = r.loc_info()
						d["code2"] = r.u32()
						d["card2"] = r.loc_info()
				C.MSG_SUMMONING, C.MSG_SPSUMMONING, C.MSG_FLIPSUMMONING:
						d["code"] = r.u32()
						d.merge(DuelMessages._strip_loc(r.loc_info()))
				C.MSG_CHAINING:
						# handler = loc_info, trigger = SHORT form
						# (u8 con, u8 loc, u32 seq - no position)
						d["code"] = r.u32()
						d["handler"] = r.loc_info()
						d["trigger"] = {
								"con": r.u8(),
								"loc": r.u8(),
								"seq": r.u32(),
						}
						d["desc"] = r.u64()
						d["chain_count"] = r.u32()
				C.MSG_CHAINED, C.MSG_CHAIN_SOLVED, C.MSG_CHAIN_NEGATED, \
				C.MSG_CHAIN_DISABLED:
						d["chain_count"] = r.u8()
				C.MSG_CARD_SELECTED:
						d["cards"] = DuelMessages._loc_count_list(r)
				C.MSG_RANDOM_SELECTED:
						d["player"] = r.u8()
						d["cards"] = DuelMessages._loc_count_list(r)
				C.MSG_BECOME_TARGET, C.MSG_BE_CHAIN_TARGET:
						d["cards"] = DuelMessages._loc_count_list(r)
				C.MSG_DAMAGE, C.MSG_RECOVER, C.MSG_PAY_LPCOST:
						d["player"] = r.u8()
						d["amount"] = r.i32()
				C.MSG_LPUPDATE:
						d["player"] = r.u8()
						d["lp"] = r.i32()
				C.MSG_EQUIP, C.MSG_UNEQUIP, C.MSG_CARD_TARGET, C.MSG_CANCEL_TARGET, \
				C.MSG_CREATE_RELATION, C.MSG_RELEASE_RELATION:
						d["card"] = r.loc_info()
						d["target"] = r.loc_info()
				C.MSG_ATTACK:
						d["attacker"] = r.loc_info()
						d["target"] = r.loc_info()
				C.MSG_BATTLE:
						d["attacker"] = r.loc_info()
						d["aa"] = r.u32()
						d["ad"] = r.u32()
						d["bd"] = r.u8()
						d["target"] = r.loc_info()
						d["da"] = r.u32()
						d["dd"] = r.u32()
						d["bd2"] = r.u8()
				C.MSG_WIN:
						d["player"] = r.u8()
						d["reason"] = r.u8()
				C.MSG_SHUFFLE_DECK, C.MSG_REFRESH_DECK, C.MSG_SWAP_GRAVE_DECK:
						d["player"] = r.u8()
				C.MSG_TAG_SWAP:
						# tag hand-off: the team's deck/hand/extra switch to
						# the tag partner's (field.cpp tag_swap): counts +
						# hand/extra contents; the deck itself stays secret.
						d["player"] = r.u8()
						d["main_count"] = r.u32()
						d["extra_count"] = r.u32()
						d["extra_p_count"] = r.u32()
						d["hand_count"] = r.u32()
						d["deck_top"] = r.u32()
						var hand_cards: Array[Dictionary] = []
						var nh := int(d["hand_count"])
						for i in nh:
								hand_cards.append({"code": r.u32(), "pos": r.u32()})
						d["hand"] = hand_cards
						var extra_cards: Array[Dictionary] = []
						var ne := int(d["extra_count"])
						for i in ne:
								extra_cards.append({"code": r.u32(), "pos": r.u32()})
						d["extra"] = extra_cards
				C.MSG_SHUFFLE_HAND, C.MSG_SHUFFLE_EXTRA:
						d["player"] = r.u8()
						var codes: Array[int] = []
						var n := r.u32()
						for i in n:
								codes.append(r.u32())
						d["codes"] = codes
				C.MSG_DECK_TOP:
						d["player"] = r.u8()
						d["seq"] = r.u32()
						d["code"] = r.u32()
						d["pos"] = r.u32()
				C.MSG_CONFIRM_CARDS:
						# player = the one who SEES the cards, then u32 count
						# of short entries (code, con, loc, seq).
						d["player"] = r.u8()
						var cards: Array[Dictionary] = []
						var n2 := r.u32()
						for i in n2:
								cards.append(r.cmd_ref())
						d["cards"] = cards
				C.MSG_TOSS_COIN:
						d["player"] = r.u8()
						d["results"] = DuelMessages._u8_list(r)
				C.MSG_TOSS_DICE:
						d["player"] = r.u8()
						d["results"] = DuelMessages._u8_list(r)
				C.MSG_ADD_COUNTER, C.MSG_REMOVE_COUNTER:
						d["counter_type"] = r.u16()
						d["con"] = r.u8()
						d["loc"] = r.u8()
						d["seq"] = r.u8()
						d["count"] = r.u16()
				C.MSG_CARD_HINT:
						d["card"] = r.loc_info()
						d["hint_type"] = r.u8()
						d["value"] = r.u64()
				C.MSG_PLAYER_HINT:
						d["player"] = r.u8()
						d["hint_type"] = r.u8()
						d["value"] = r.u64()
				C.MSG_SHOW_HINT:
						# legacy free-text hint: player, u32 length, bytes
						d["player"] = r.u8()
						var len_ := r.u32()
						d["text"] = r.buf.slice(r.pos, r.pos + len_).get_string_from_utf8()
						r.pos += len_
				C.MSG_MISSED_EFFECT:
						d["card"] = r.loc_info()
						d["code"] = r.u32()
				C.MSG_MATCH_KILL:
						d["code"] = r.u32()
				C.MSG_FIELD_DISABLED:
						# ONE u32: player 0's disabled zone mask in the low
						# 16 bits, player 1's in the high 16
						d["flag"] = r.u32()
				C.MSG_REMOVE_CARDS:
						d["cards"] = DuelMessages._loc_count_list(r)
				C.MSG_ANNOUNCE_RACE:
						d["player"] = r.u8()
						d["count"] = r.u8()
						d["available"] = r.u64()
				C.MSG_ANNOUNCE_ATTRIB:
						d["player"] = r.u8()
						d["count"] = r.u8()
						d["available"] = r.u32()
				C.MSG_ANNOUNCE_CARD, C.MSG_ANNOUNCE_NUMBER:
						d["player"] = r.u8()
						var opts: Array[int] = []
						var n3 := r.u8()
						for i in n3:
								opts.append(r.u64())
						d["options"] = opts
				# ------------- selects (need a response) -------------
				C.MSG_SELECT_BATTLECMD:
						DuelMessages._parse_battle_cmd(r, d)
				C.MSG_SELECT_IDLECMD:
						DuelMessages._parse_idle_cmd(r, d)
				C.MSG_SELECT_EFFECTYN:
						d["player"] = r.u8()
						d["code"] = r.u32()
						d["card"] = r.loc_info()
						d["desc"] = r.u64()
				C.MSG_SELECT_YESNO:
						d["player"] = r.u8()
						d["desc"] = r.u64()
				C.MSG_SELECT_OPTION:
						d["player"] = r.u8()
						var options: Array[int] = []
						var n4 := r.u8()
						for i in n4:
								options.append(r.u64())
						d["options"] = options
				C.MSG_SELECT_CARD:
						d["player"] = r.u8()
						d["cancelable"] = r.u8() != 0
						d["min"] = r.u32()
						d["max"] = r.u32()
						d["cards"] = DuelMessages._card_count_list(r)
				C.MSG_SELECT_TRIBUTE:
						d["player"] = r.u8()
						d["cancelable"] = r.u8() != 0
						d["min"] = r.u32()
						d["max"] = r.u32()
						var cards2: Array[Dictionary] = []
						var n5 := r.u32()
						for i in n5:
								# short entry + u8 release_param
								var cr := r.cmd_ref()
								cr["release_param"] = r.u8()
								cards2.append(cr)
						d["cards"] = cards2
				C.MSG_SELECT_CHAIN:
						d["player"] = r.u8()
						d["spe_count"] = r.u8()
						d["forced"] = r.u8() != 0
						d["hint_timing"] = r.u32()
						d["hint_timing_other"] = r.u32()
						var chains: Array[Dictionary] = []
						var n6 := r.u32()
						for i in n6:
								var ch := r.card_ref()
								ch["desc"] = r.u64()
								ch["mode"] = r.u8()
								chains.append(ch)
						d["chains"] = chains
				C.MSG_SELECT_PLACE, C.MSG_SELECT_DISFIELD:
						d["player"] = r.u8()
						d["count"] = r.u8()
						d["flag"] = r.u32()
				C.MSG_SELECT_POSITION:
						d["player"] = r.u8()
						d["code"] = r.u32()
						d["positions"] = r.u8()
				C.MSG_SELECT_COUNTER:
						d["player"] = r.u8()
						d["counter_type"] = r.u16()
						d["count"] = r.u16()
						var cards3: Array[Dictionary] = []
						var n7 := r.u32()
						for i in n7:
								var cc := {"code": r.u32(), "con": r.u8(), "loc": r.u8(), "seq": r.u8()}
								cc["count"] = r.u16()
								cards3.append(cc)
						d["cards"] = cards3
				C.MSG_SELECT_SUM:
						d["player"] = r.u8()
						d["select_mode"] = r.u8()
						d["acc"] = r.u32()
						d["min"] = r.u32()
						d["max"] = r.u32()
						var must: Array[Dictionary] = []
						var nm := r.u32()
						for i in nm:
								var mc := r.card_ref()
								mc["sum_param"] = r.u32()
								must.append(mc)
						d["must_select"] = must
						d["cards"] = DuelMessages._card_count_list(r)
						for card in d["cards"]:
								card["sum_param"] = r.u32()
				C.MSG_SELECT_UNSELECT_CARD:
						d["player"] = r.u8()
						d["finishable"] = r.u8() != 0
						d["cancelable"] = r.u8() != 0
						d["min"] = r.u32()
						d["max"] = r.u32()
						d["cards"] = DuelMessages._card_count_list(r)
						d["unselect_cards"] = DuelMessages._card_count_list(r)
				C.MSG_SORT_CHAIN, C.MSG_SORT_CARD:
						d["player"] = r.u8()
						var cards4: Array[Dictionary] = []
						var n8 := r.u32()
						for i in n8:
								# ROUND 65: the core writes (code u32, con u8, loc u8, seq u32) -
					# the old loc u32 read consumed 3 phantom bytes per entry and
					# desynced the whole packet (the garbage refs crashed get_card
					# with the "Out of bounds get index 3" class).
									cards4.append({"code": r.u32(), "con": r.u8(), "loc": r.u8(), "seq": r.u32()})
						d["cards"] = cards4
				_:
						# unmapped: keep raw payload size so the driver can warn
						d["payload_size"] = size - 1
		return d
