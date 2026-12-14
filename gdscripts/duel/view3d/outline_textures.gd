# outline_textures.gd - generated outline / phase-pill textures.
# Split out of duel_view_3d.gd (single-responsibility module; the
# root DuelView3D owns the state and delegates here - see the root
# header for the overall design notes).
class_name View3DOutlineTextures
extends RefCounted

var view: DuelView3D


func _init(v: DuelView3D) -> void:
				view = v


## Generated outline textures (white borders - tinted by the material).
static var _outline_cache := {}


## Generated phase-pill textures (see make_pill_texture).
static var _pill_cache := {}


# ============================================================
# OUTLINE TEXTURES (generated - no external assets needed)
# ============================================================
## A white outline square: thick border + brighter corner accents + a
## very faint fill. Tinted per zone via the material's albedo_color.
static func make_outline_texture() -> ImageTexture:
				return _outline_tex(128, 128, 7)


## ROUND 35 - the phase pills carry REAL glossy textures ("give the
## phase buttons textures", the reference strip's aqua pills): a dark
## rim RING, a light inner ring, a bright SPECULAR band under the top
## rim, a strong vertical body gradient and a shaded bottom edge; the
## pressed variant flips the gloss to the bottom edge for the inset
## look. The texture is near-white grayscale so the button's albedo
## tint colors it; `bright` scales it (hover = brighter, disabled =
## dimmer), `inset` flips the bevel. The structure is deliberately
## pronounced - the old faint two-stop gradient read as a flat fill.
static func make_pill_texture(bright := 1.0, inset := false) -> ImageTexture:
				var key := "pill3/%.3f/%s" % [bright, str(inset)]
				if _pill_cache.has(key):
								return _pill_cache[key]
				var w := 256
				var h := 96
				var radius := 40.0
				var rim := 7.0
				var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
				var hx := w * 0.5
				var hy := h * 0.5
				for y in h:
								for x in w:
												# rounded-rect signed distance (pixel centers)
												var p := Vector2(x - hx + 0.5, y - hy + 0.5)
												var q := Vector2(absf(p.x) - (hx - radius),
																				absf(p.y) - (hy - radius))
												var sd := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() \
																				+ minf(maxf(q.x, q.y), 0.0) - radius
												if sd > 0.0:
																img.set_pixel(x, y, Color(0, 0, 0, 0))
																continue
												var t := (p.y + hy) / float(h)   # 0 top .. 1 bottom
												# glossy body gradient: bright top -> deep bottom
												var v := 0.92 - 0.38 * t
												if not inset:
																# specular band under the top rim
																if p.y < -hy + rim + 15.0:
																				var g1 := clampf((p.y + hy - rim) / 15.0, 0.0, 1.0)
																				v += 0.14 * (1.0 - g1)
																# shaded inner bottom edge
																if p.y > hy - rim - 10.0:
																				var g2 := clampf((hy - rim - p.y) / 10.0, 0.0, 1.0)
																				v -= 0.10 * (1.0 - g2)
												else:
																# pressed: the gloss flips to the bottom
																if p.y > hy - rim - 15.0:
																				var g3 := clampf((hy - p.y - rim) / 15.0, 0.0, 1.0)
																				v += 0.12 * (1.0 - g3)
																if p.y < -hy + rim + 10.0:
																				var g4 := clampf((p.y + hy - rim) / 10.0, 0.0, 1.0)
																				v -= 0.10 * (1.0 - g4)
												# light inner ring separating rim from the body
												if sd > -(rim + 3.0):
																v = 0.62
												# dark rim ring (the pill's outline)
												if sd > -rim:
																v = 0.20
												v = clampf(v * bright, 0.0, 1.0)
												img.set_pixel(x, y, Color(v, v, v, 1.0))
				var tex := ImageTexture.create_from_image(img)
				_pill_cache[key] = tex
				return tex


static func _outline_tex(w: int, h: int, border: int) -> ImageTexture:
				var key := "%d/%d/%d" % [w, h, border]
				if _outline_cache.has(key):
								return _outline_cache[key]
				var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
				img.fill(Color(1, 1, 1, 0.055))
				var line := Color(1, 1, 1, 0.92)
				img.fill_rect(Rect2i(0, 0, w, border), line)
				img.fill_rect(Rect2i(0, h - border, w, border), line)
				img.fill_rect(Rect2i(0, 0, border, h), line)
				img.fill_rect(Rect2i(w - border, 0, border, h), line)
				# corner accents (deliberate playmat look)
				var accent := border + 5
				img.fill_rect(Rect2i(0, 0, accent, accent), Color(1, 1, 1, 1))
				img.fill_rect(Rect2i(w - accent, 0, accent, accent), Color(1, 1, 1, 1))
				img.fill_rect(Rect2i(0, h - accent, accent, accent), Color(1, 1, 1, 1))
				img.fill_rect(Rect2i(w - accent, h - accent, accent, accent), Color(1, 1, 1, 1))
				var tex := ImageTexture.create_from_image(img)
				_outline_cache[key] = tex
				return tex
