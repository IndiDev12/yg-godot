# messages/responses.gd
# RESPONSE BUILDERS section of DuelMessages, split out 1:1 (see
# DuelMessages.gd): raw little-endian response byte builders plus the
# SELECT_SUM solver / validator. Static namespace - external call
# sites stay on DuelMessages.resp_* / solve_sum / validate_sum.
class_name MessagesResponses
extends RefCounted

# ============================================================
# RESPONSE BUILDERS (core expects little-endian raw bytes)
# ============================================================
#
# Card-list responses follow the core's ProgressiveBuffer layout
# (field.cpp parse_response_cards): [i32 0 = u32 indices][u32 count]
# followed by the indices as u32s. -1 (i32) cancels when the select
# allows it; type 1/2 variants (u16/u8 indices) exist but u32 is the
# safe universal form.

## int32 response: the (index << 16) | command form used by the
## idle / battle command selects and simple option picks.
static func resp_command(command: int, index: int = 0) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(4)
		b.encode_s32(0, (index << 16) | command)
		return b

## int32 response: a plain value (yes/no, option index, position).
static func resp_i32(value: int) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(4)
		b.encode_s32(0, value)
		return b

## int64 response (announce race style answers).
static func resp_i64(value: int) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(8)
		b.encode_s64(0, value)
		return b

## Card-list response: [i32 0][u32 count][u32 indices...]. An EMPTY
## list is a valid "confirm without picks" (min == 0 selects, e.g.
## direct attack); use resp_i32(-1) to CANCEL a cancelable select.
static func resp_card_indices(indices: Array) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(8)
		b.encode_s32(0, 0)
		b.encode_u32(4, indices.size())
		for idx in indices:
				b.resize(b.size() + 4)
				b.encode_u32(b.size() - 4, int(idx))
		return b

## select_unselect_card response: [i32 1][i32 global index] - one
## card per round (index over select_cards + unselect_cards).
static func resp_unselect_card(index: int) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(8)
		b.encode_s32(0, 1)
		b.encode_s32(4, index)
		return b

## Zone response for select_place / select_disfield: for every pick a
## triple (owner 0/1, LOCATION_*, sequence).
static func resp_places(picks: Array) -> PackedByteArray:
		var b := PackedByteArray()
		for pick in picks:
				b.append(int(pick["con"]))
				b.append(int(pick["loc"]))
				b.append(int(pick["seq"]))
		return b

## Counter distribution response: u16 per card (select_counter).
static func resp_counters(counts: Array) -> PackedByteArray:
		var b := PackedByteArray()
		for c in counts:
				b.encode_u16(b.size(), int(c))
		return b

## select_sum response: same card-list layout as select_card (the
## indices cover the OPTIONAL selectable list - must-select cards are
## always included by the core itself).
static func resp_sum(indices: Array) -> PackedByteArray:
		return resp_card_indices(indices)


## SELECT_SUM solver - picks a legal material selection for the core's
## `select_sum_check1` walk (playerop.cpp): every chosen card
## contributes its sum_param low word (or the high word when present),
## the total must consume `acc` EXACTLY (max > 0 variant, count within
## [min, max]), or satisfy the K-greater bounds (max == 0 variant:
## max-total >= acc and min-total minus the smallest min < acc).
## Returns the picked INDICES into the optional list, or an empty
## array when the prompt cannot be satisfied (the caller must then
## abort instead of answering garbage - a bad answer would RETRY-loop).
static func solve_sum(prompt: Dictionary) -> Array:
		var must: Array = prompt.get("must_select", [])
		var cards: Array = prompt.get("cards", [])
		var acc: int = int(prompt.get("acc", 0))
		var min_n: int = int(prompt.get("min", 1))
		var max_n: int = int(prompt.get("max", 1))
		var k_greater := max_n == 0
		if k_greater:
				max_n = maxi(min_n, cards.size())
		# must-select cards always contribute - their flexible value
		# (high word when present) matters too, so they join the search
		# as forced picks.
		var forced: Array = []
		for i in must.size():
				forced.append(int((must[i] as Dictionary).get("sum_param", 0)))
		var values: Array = []
		for i in cards.size():
				values.append(int((cards[i] as Dictionary).get("sum_param", 0)))
		if k_greater:
				return _solve_k_greater(forced, values, acc, min_n, max_n)
		return _solve_exact(forced, values, acc, min_n, max_n)


## One card's (low, high) contribution words; high only counts > 0.
static func _sum_words(param: int) -> Array:
		var lo: int = param & 0xffff
		var hi: int = param >> 16
		return [lo, hi] if hi > 0 else [lo]


## Exact-sum variant: DFS over forced (must pick) + optional cards,
## each contributing one of its words; total must equal acc and the
## optional pick count must stay within [min_n, max_n].
static func _solve_exact(forced: Array, values: Array, _acc: int, min_n: int, max_n: int) -> Array:
		# start from the must-selects: any of their word choices
		var combos := [0]
		for param in forced:
				var words := _sum_words(int(param))
				var next: Array = []
				for base in combos:
						for w in words:
								next.append(int(base) + w)
				combos = next
		# optional picks: bounded depth-first over the value list
		var n := values.size()
		for target in combos:
				var best := _exact_dfs(values, 0, n, target, min_n, max_n, [])
				if not best.is_empty():
						return best
				# empty selection can still be legal when everything is
				# covered by musts and min == 0
				if target == 0 and min_n == 0:
						return []
		return []


static func _exact_dfs(values: Array, idx: int, n: int, target: int, min_n: int, max_n: int, picked: Array) -> Array:
		if target == 0 and picked.size() >= min_n and picked.size() <= max_n:
				return picked.duplicate()
		if idx >= n or target < 0 or picked.size() >= max_n:
				return []
		# prune: even taking every remaining value (max word) cannot reach
		var remaining_max := 0
		for j in range(idx, n):
				var words := _sum_words(int(values[j]))
				remaining_max += int(words[words.size() - 1])
		if remaining_max < target:
				return []
		# skip this card
		var skip := _exact_dfs(values, idx + 1, n, target, min_n, max_n, picked)
		if not skip.is_empty():
				return skip
		# take this card with each of its words
		for w in _sum_words(int(values[idx])):
				picked.append(idx)
				var res := _exact_dfs(values, idx + 1, n, target - int(w), min_n, max_n, picked)
				if not res.is_empty():
						return res
				picked.pop_back()
		return []


## SELECT_SUM validation for a USER-picked optional set (round 29: the
## manual material UI). Mirrors the core's response check exactly
## (playerop.cpp SelectSum): exact mode (`max` > 0) - pick count within
## [min, max] and must-selects + picked params can consume `acc` through
## the select_sum_check1 word walk; K-greater mode (`max` == 0) - the
## max-total must reach acc while (total - smallest-min) stays below.
## Returns {valid, note} - note is a short human status for the pick bar.
static func validate_sum(prompt: Dictionary, picked: Array) -> Dictionary:
		var must: Array = prompt.get("must_select", [])
		var cards: Array = prompt.get("cards", [])
		var acc: int = int(prompt.get("acc", 0))
		var min_n: int = int(prompt.get("min", 1))
		var max_n: int = int(prompt.get("max", 1))
		var k_greater := max_n == 0
		if picked.size() > cards.size():
				return {"valid": false, "note": "too many cards"}
		if not k_greater and (picked.size() < min_n or picked.size() > max_n):
				return {"valid": false, "note": "need %d-%d cards" % [min_n, max_n]}
		var params: Array = []
		for m in must:
				params.append(int((m as Dictionary).get("sum_param", 0)))
		for idx in picked:
				if int(idx) < 0 or int(idx) >= cards.size():
						return {"valid": false, "note": "bad index"}
				params.append(int((cards[int(idx)] as Dictionary).get("sum_param", 0)))
		if k_greater:
				var sum := 0
				var mx := 0
				var mn := 1 << 30
				for p in params:
						var o1 := int(p) & 0xffff
						var o2 := int(p) >> 16
						var ms: int = o2 if (o2 and o2 < o1) else o1
						sum += ms
						mx += o2 if o2 > o1 else o1
						if ms < mn:
								mn = ms
				var valid: bool = mx >= acc and (sum - mn) < acc
				return {"valid": valid, "note": "sum %d-%d vs %d" % [sum, mx, acc]}
		# exact mode: walk the word choices (must-first order like the core)
		var ok := _exact_walk(params, 0, acc)
		var total := 0
		for p in params:
				total += int(p) & 0xffff
		return {"valid": ok, "note": "target %d - current base %d" % [acc, total]}


## select_sum_check1 over a FIXED param list (every word choice explored).
static func _exact_walk(params: Array, idx: int, acc: int) -> bool:
		var p := int(params[idx])
		var o1: int = int(p) & 0xffff
		var o2: int = int(p) >> 16
		if idx == params.size() - 1:
				return acc == o1 or (o2 > 0 and acc == o2)
		if acc > o1 and _exact_walk(params, idx + 1, acc - o1):
				return true
		return o2 > 0 and acc > o2 and _exact_walk(params, idx + 1, acc - o2)


## K-greater variant (max == 0): the selection's max-total must reach
## acc while its min-total (minus the smallest min) stays below - take
## the biggest max-values first, then trim.
static func _solve_k_greater(forced: Array, values: Array, acc: int, min_n: int, max_n: int) -> Array:
		var order: Array = []
		for i in values.size():
				var words := _sum_words(int(values[i]))
				order.append([int(words[words.size() - 1]), int(words[0]), i])
		order.sort_custom(func(a, b): return a[0] > b[0])
		var picked: Array = []
		var mx := 0
		var mn_total := 0
		var mn_smallest := 1 << 30
		for param in forced:
				var words := _sum_words(int(param))
				mx += int(words[words.size() - 1])
				var ms := int(words[0])
				mn_total += ms
				mn_smallest = mini(mn_smallest, ms)
		for entry in order:
				if picked.size() >= max_n:
						break
				if mx >= acc and mn_total - mn_smallest < acc:
						break
				picked.append(int(entry[2]))
				mx += int(entry[0])
				mn_total += int(entry[1])
				mn_smallest = mini(mn_smallest, int(entry[1]))
		if mx >= acc and mn_total - mn_smallest < acc and picked.size() >= min_n:
				return picked
		return []
