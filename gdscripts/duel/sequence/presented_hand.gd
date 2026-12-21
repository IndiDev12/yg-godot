# sequence/presented_hand.gd
# ROUND 65 - THE PRESENTATION HAND PROJECTION (the presentation state).
#
# The duel keeps TWO related representations of one hand (the owner's
# requested separation - "separate gameplay state from presentation
# state"):
#
#   GAMEPLAY state    - DuelState.zones[p][LOCATION_HAND], the AUTHORI-
#                      TATIVE mirror the engine's already-applied event
#                      stream maintains. It runs AHEAD of the playback
#                      (the driver applies a whole batch at once).
#
#   PRESENTATION state- THIS projection: the ordered list of cards whose
#                      hand-arrival / hand-departure / hand-shuffle
#                      presentation event has actually PLAYED on the
#                      paced timeline. It is maintained by the DUEL
#                      SEQUENCE CONTROLLER alone, at each event's own
#                      STATE-APPLICATION stage - never by the batch.
#
# Every hand-row solve (the arrangement waves), every settle and every
# layout pass reads THIS list, so the row can NEVER disagree with what
# has actually played:
#   - a card whose arrival event is still queued is NOT a member yet -
#     no pre-opened hole at its future slot, no view spawned at its
#     final slot, no pop-in ("the new hand cards appear before the
#     drawing animation itself");
#   - a card whose LEAVING event is still queued IS still a member - it
#     keeps its slot until its own flight plays (no eager compression
#     into a still-sitting leaver), and the row re-solves exactly ONCE
#     at that event ("the resort loops 2, 3, 4 times");
#   - MSG_SHUFFLE_HAND adopts the engine's new order for the MEMBERS -
#     the privacy resort deals out exactly the cards that played.
#
# The projection also DERIVES the compatibility track the view consumes
# (the pending / departing dictionaries, see DuelSequenceController
# ._refresh_hand_track): pending = in the state hand but not yet a
# member; departing = a member the state hand already dropped. The old
# batch-time bookkeeping tracked both by guessing ahead of the playback
# (index math tail fallbacks that mis-pended the wrong card); the
# derivation is exact by construction because it compares the two
# models AT SOLVE TIME.
class_name DuelPresentedHand
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

## Per-player ordered projection (index 0 = leftmost presented slot).
var _cards: Array = [[], []]


func _init() -> void:
        pass


## Both rows empty (a fresh duel: the opening deals arrive at their own
## MSG_DRAW events).
func reset() -> void:
        _cards[0] = []
        _cards[1] = []


## The raw ordered projection of one side (the caller filters live
## members through the state - see DuelView3D.presented_hand_cards).
func cards(p: int) -> Array:
        if p < 0 or p > 1:
                return []
        return _cards[p]


## One hand ARRIVAL presented (a MSG_DRAW / a MSG_MOVE into the hand):
## the card joins the projection's END - the most-right presented slot,
## matching the arrival-rank rule (the newest card lands most-right).
func note_arrival(p: int, card) -> void:
        if p < 0 or p > 1 or card == null:
                return
        var row: Array = _cards[p]
        if not row.has(card):
                row.append(card)


## One hand DEPARTURE presented (a MSG_MOVE out of the hand): the card
## leaves the projection at the instant its own outbound flight starts -
## the row's ONE close re-solves for the reduced member count.
func note_departure(p: int, card) -> void:
        if p < 0 or p > 1 or card == null:
                return
        (_cards[p] as Array).erase(card)


## MSG_SHUFFLE_HAND: the engine's NEW hand order re-orders the
## MEMBERS (cards whose events have all played). Non-member strays -
## a queued arrival's card the state already holds - stay out until
## their own arrival events append them; a queued leaver stays a
## member until its own event drops it (its own close owns the wave).
func adopt_state_order(p: int, state_order: Array) -> void:
        if p < 0 or p > 1:
                return
        var row: Array = _cards[p]
        var members: Array = []
        for card in state_order:
                if card != null and row.has(card):
                        members.append(card)
        # keep any leftover member (a still-sitting leaver the state order no
        # longer names) at the END - its own departure event removes it
        for card in row:
                if card != null and not members.has(card):
                        members.append(card)
        _cards[p] = members


## The queue drained / a tag swap rebuilt the hand: every event of the
## batch played, so the projection IS the state hand - cards whose
## events never animated land through the drain sync as before.
func rebuild_from_state(p: int, state_hand: Array) -> void:
        if p < 0 or p > 1:
                return
        var row: Array = []
        for card in state_hand:
                if card != null:
                        row.append(card)
        _cards[p] = row


## An untagged hand DEPARTURE's identity: the projection member the
## state hand already dropped (its leaving event applied to the state
## but the tag is missing). Null when no such member exists.
func lookup_departing(p: int, state) -> Variant:
        if p < 0 or p > 1 or state == null:
                return null
        var hand: Array = state.zones[p][C.LOCATION_HAND]
        for card in _cards[p]:
                if card != null and not hand.has(card):
                        return card
        return null
