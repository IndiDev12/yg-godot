# duel_state_badges.gd
# Card-state overlay textures (round 29): the engine's QUERY_STATUS word
# carries live states like STATUS_DISABLED ("this card's effects are
# negated") or STATUS_FORBIDDEN ("this card cannot be used"). The client
# shows them as OVERLAY BADGES:
#   - on the 3D hand / field cards (duel_card_view.gd's overlay quad)
#   - in the thumbnail badges of the response popups
#   - listed in the player avatar state popup
#
# No art ships for these states, so the textures are generated once
# (cached): a red "ban circle" for negated effects, a dark bar badge for
# forbidden cards. Everything is drawn with Image pixel loops at a fixed
# size, like make_outline_texture in the 3D view.
class_name DuelStateBadges
extends RefCounted

const C := preload("res://gdscripts/duel/DuelConstants.gd")

const TEX_SIZE := 96

static var _cache := {}

## Texture for one state kind ("negated" / "forbidden").
static func get_texture(kind: String) -> Texture2D:
        if _cache.has(kind):
                return _cache[kind]
        var img := Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
        img.fill(Color(0, 0, 0, 0))
        if kind == "negated":
                _draw_ban(img, Color(0.86, 0.1, 0.12))
        elif kind == "forbidden":
                _draw_forbidden(img)
        _cache[kind] = ImageTexture.create_from_image(img)
        return _cache[kind]


## The overlay badge(s) a card's live STATUS word deserves:
## [{kind, texture, label, tooltip}] - shown on the 3D overlay and in
## popup thumbnail badges.
static func badges_for_status(status: int) -> Array:
        var out: Array = []
        if (status & C.STATUS_DISABLED) != 0:
                out.append({
                        "kind": "negated",
                        "texture": get_texture("negated"),
                        "label": "NEGATED",
                        "tooltip": "This card's effects are negated",
                })
        if (status & C.STATUS_FORBIDDEN) != 0:
                out.append({
                        "kind": "forbidden",
                        "texture": get_texture("forbidden"),
                        "label": "FORBIDDEN",
                        "tooltip": "This card cannot be used",
                })
        return out


# ============================================================
# PIXEL DRAWING
# ============================================================

## A filled ring + a 45 degree slash through it (the classic "no" sign),
## with a thin dark outline for visibility on any art.
static func _draw_ban(img: Image, color: Color) -> void:
        var s := img.get_size()
        var c := Vector2(s.x * 0.5, s.y * 0.5)
        var r_outer := s.x * 0.40
        var r_inner := s.x * 0.33
        var outline := Color(0.05, 0.02, 0.02, 0.85)
        # ring with outline
        for y in s.y:
                for x in s.x:
                        var d := Vector2(x, y).distance_to(c)
                        if d <= r_outer + 2.0 and d >= r_inner - 2.0:
                                var edge := (d > r_outer) or (d < r_inner)
                                var col := outline if edge else color
                                _blend_px(img, x, y, col)
        # the slash: distance from the center line, band width ~ ring width
        var n := Vector2(1.0, 1.0).normalized()
        var d_center := (c - Vector2(s.x * 0.12, s.y * 0.88)).normalized()
        for y in s.y:
                for x in s.x:
                        var v := Vector2(x, y) - c
                        var proj := v.dot(d_center)
                        var perp := absf(v.dot(n))
                        if proj >= -r_inner * 0.98 and proj <= r_inner * 0.98 and perp <= 4.5:
                                _blend_px(img, x, y, color)
                        elif proj >= -r_inner * 0.98 and proj <= r_inner * 0.98 and perp <= 6.5:
                                _blend_px(img, x, y, outline)


## A dark rounded square with a white horizontal bar - reads as
## "locked / cannot be used" at thumbnail size.
static func _draw_forbidden(img: Image) -> void:
        var s := img.get_size()
        var back := Color(0.35, 0.02, 0.06, 0.92)
        var outline := Color(0.05, 0.02, 0.02, 0.9)
        var bar := Color(0.98, 0.95, 0.9, 0.95)
        var m := 8.0
        for y in s.y:
                for x in s.x:
                        if x < m or y < m or x >= s.x - m or y >= s.y - m:
                                continue
                        # rounded corners
                        var cx := clampf(x, m + 14.0, s.x - m - 15.0)
                        var cy := clampf(y, m + 14.0, s.y - m - 15.0)
                        if Vector2(x, y).distance_to(Vector2(cx, cy)) > 14.0:
                                continue
                        var is_border := x <= m + 2 or y <= m + 2 or x >= s.x - m - 3 or y >= s.y - m - 3
                        var col := outline if is_border else back
                        var mid_band := absf(y - s.y * 0.5)
                        if mid_band <= 7.5:
                                col = bar
                        elif mid_band <= 10.5:
                                col = outline
                        _blend_px(img, x, y, col)


static func _blend_px(img: Image, x: int, y: int, color: Color) -> void:
        if color.a >= 1.0:
                img.set_pixel(x, y, color)
        else:
                var base := img.get_pixel(x, y)
                var a := color.a + base.a * (1.0 - color.a)
                if a <= 0.001:
                        return
                var out := Color(
                        (color.r * color.a + base.r * base.a * (1.0 - color.a)) / a,
                        (color.g * color.a + base.g * base.a * (1.0 - color.a)) / a,
                        (color.b * color.a + base.b * base.a * (1.0 - color.a)) / a,
                        a
                )
                img.set_pixel(x, y, out)
