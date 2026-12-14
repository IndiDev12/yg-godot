extends TextureRect

const CARD_RATIO := 24.0 / 35.0 # width / height
# base minimum height from the scene (120 x 175) - the cap never shrinks
# the card below its designed base size
const BASE_MIN_HEIGHT := 175.0

var flip_tween: Tween
var next_texture: Texture2D = null
# the card cover (card back) - every reveal animation starts face-down on it
var cover_texture: Texture2D = null

func _ready() -> void:
        resized.connect(_update_pivot)
        _update_pivot()
        # the scene assigns the card cover as the initial texture: keep it as
        # the face-down side that every reveal animation starts from
        cover_texture = texture
        # the height cap tracks the PREVIEW PANE size, not only this rect's
        # width - re-apply it whenever the pane (PreviewContainer) is resized
        # so the card follows pane height changes too
        var pane_vbox := _preview_vbox()
        if pane_vbox != null:
                pane_vbox.resized.connect(_apply_card_height)

func _notification(what: int) -> void:
        if what == NOTIFICATION_RESIZED:
                _apply_card_height()

## The card keeps its aspect ratio with the pane width, so its height follows
## the width: custom_minimum_size.y = width / CARD_RATIO. The height is capped
## at the space the preview pane can REALLY offer (pane height minus the
## minimum the name / description below still need), so widening the preview
## column keeps growing the card until it fills the whole pane instead of
## stopping at an arbitrary fraction of the viewport.
func _apply_card_height() -> void:
        var target_height := size.x / CARD_RATIO
        target_height = minf(target_height, _available_height_cap())
        if custom_minimum_size.y != target_height:
                custom_minimum_size.y = target_height

## PreviewContainer (the VBox that holds the card row and the CardInfo
## column) - walked up from this rect instead of hard-coded paths so the
## component also works inside test scenes.
func _preview_vbox() -> Control:
        var hbox := get_parent() as Control
        if hbox == null:
                return null
        return hbox.get_parent() as Control

## How much vertical space the card may claim: the preview pane height minus
## the minimum room the CardInfo column (card name / ATK-DEF header +
## description) still needs. Never below the base minimum from the scene.
func _available_height_cap() -> float:
        var vbox := _preview_vbox()
        if vbox == null or not vbox is VBoxContainer:
                return get_viewport_rect().size.y
        var cap := vbox.size.y - float(vbox.get_theme_constant("separation"))
        var info := vbox.get_node_or_null("CardInfo") as Control
        if info != null:
                cap -= info.get_combined_minimum_size().y
        return maxf(cap, BASE_MIN_HEIGHT)

func _update_pivot() -> void:
        pivot_offset = size * 0.5

## ROUND 47: direct texture swaps with NO flip animation - the
## unknown-card cover (hovering a card the viewer may not identify) and
## the silent full-art upgrade when the loader's worker thread lands it.
func set_texture_direct(new_tex: Texture2D) -> void:
        if new_tex == null or new_tex == texture:
                return
        if flip_tween != null and flip_tween.is_valid():
                flip_tween.kill()
        next_texture = null
        scale = Vector2.ONE
        texture = new_tex


## ROUND 47: show the card COVER directly (the unknown-card preview).
func set_cover_direct() -> void:
        if flip_tween != null and flip_tween.is_valid():
                flip_tween.kill()
        next_texture = null
        scale = Vector2.ONE
        if cover_texture != null:
                texture = cover_texture


## Flip animation: the card starts FACE-DOWN on the card cover, then flips
## over - the visual effect of a card being revealed by flipping it. When a
## NEW card is hovered while a flip is still running, the running animation
## is killed and a FRESH flip starts from the FIRST frame with the new
## texture - never a hard skip to the end state.
## ROUND 47: SNAPPY - the beat + halves shrunk (0.06 + 0.1 + 0.1 down to
## 0.12 total): hovering through a list of cards no longer reads laggy.
func play_flip_animation(new_tex: Texture2D) -> void:
        # re-hovering the very card that is already fully shown does nothing
        if new_tex == texture and next_texture == null \
                        and (flip_tween == null or not flip_tween.is_valid()):
                return

        # interrupt whatever is running and start over from frame one
        if flip_tween != null and flip_tween.is_valid():
                flip_tween.kill()
        next_texture = new_tex
        _update_pivot()
        scale = Vector2.ONE
        # the animation STARTS on the card cover: the preview turns face-down
        # first, so the flip reads as "turning the card over to reveal it"
        if cover_texture != null:
                texture = cover_texture

        flip_tween = create_tween()
        flip_tween.set_trans(Tween.TRANS_QUAD)
        flip_tween.set_ease(Tween.EASE_IN_OUT)

        # ... the face-down card flips shut ...
        flip_tween.tween_property(self, "scale:x", 0.0, 0.06)
        # ... swap to the card face ...
        flip_tween.tween_callback(_update_preview_card)
        # ... and the face flips open again, revealing the card
        flip_tween.tween_property(self, "scale:x", 1.0, 0.06)

func _update_preview_card() -> void:
        if next_texture:
                texture = next_texture
                next_texture = null
