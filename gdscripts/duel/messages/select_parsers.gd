# messages/select_parsers.gd
# BIG SELECT PARSERS section of DuelMessages, split out 1:1 (see
# DuelMessages.gd): the two long multi-list select prompt parsers.
# Static namespace - reached via the DuelMessages._parse_* delegators.
class_name MessagesSelectParsers
extends RefCounted

# ============================================================
# BIG SELECT PARSERS
# ============================================================

## MSG_SELECT_BATTLECMD: activatable chains, attackable monsters,
## to-M2 / to-EP availability. Chain entries are the SHORT command
## form + desc + mode; attackable entries carry an u8 sequence and a
## direct-attack flag (exactly how the core writes them).
static func _parse_battle_cmd(r: DuelMessages.Reader, d: Dictionary) -> void:
		d["player"] = r.u8()
		var chains: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				var ch := r.cmd_ref()
				ch["desc"] = r.u64()
				ch["mode"] = r.u8()
				chains.append(ch)
		d["chains"] = chains
		var attackable: Array[Dictionary] = []
		var n2 := r.u32()
		for i in n2:
				var cr := {"code": r.u32(), "con": r.u8(), "loc": r.u8(), "seq": r.u8()}
				cr["direct"] = r.u8() != 0
				attackable.append(cr)
		d["attackable"] = attackable
		d["to_m2"] = r.u8() != 0
		d["to_ep"] = r.u8() != 0


## MSG_SELECT_IDLECMD: the five idle command lists (SHORT entries -
## code, con, loc, seq), the activatable chains (+ desc, mode) and
## the to-battle / to-end / can-shuffle phase buttons.
static func _parse_idle_cmd(r: DuelMessages.Reader, d: Dictionary) -> void:
		d["player"] = r.u8()
		d["summonable"] = DuelMessages._cmd_count_list(r)
		d["spsummonable"] = DuelMessages._cmd_count_list(r)
		# reposition entries are the SHORT 7-byte form (u8 seq!) - see
		# Reader.repos_ref; using cmd_ref here desyncs the packet
		d["repositionable"] = DuelMessages._repos_count_list(r)
		d["msetable"] = DuelMessages._cmd_count_list(r)
		d["ssetable"] = DuelMessages._cmd_count_list(r)
		var chains: Array[Dictionary] = []
		var n := r.u32()
		for i in n:
				var ch := r.cmd_ref()
				ch["desc"] = r.u64()
				ch["mode"] = r.u8()
				chains.append(ch)
		d["chains"] = chains
		d["to_bp"] = r.u8() != 0
		d["to_ep"] = r.u8() != 0
		d["can_shuffle"] = r.u8() != 0
