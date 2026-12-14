# Wallpapers

How the wallpaper (background) system works and how to create wallpapers
of every supported type.

## 1. Concept

- A wallpaper renders **behind the whole editor** (a full-rect layer
  inserted as the first child of the scene root, so every panel draws on
  top of it).
- Panels and bars are semi-transparent in themes that configure a low
  `panel_alpha` (see [themes.md](themes.md)), so the wallpaper shines
  through them.
- A **Dim** slider (Settings -> Wallpaper, 0 - 85%) overlays darkness so
  card text stays readable on busy backgrounds.
- A wallpaper is a **folder** inside `assets/wallpapers/` (bundled) or
  `user://wallpapers/` (user-added). The folder becomes selectable when
  it contains a `wallpaper.tscn` scene and/or a `wallpaper.cfg` guide.
- The registry re-scans the folders every time the Settings dialog
  opens - drop a folder in and it appears, no restart. The selection
  persists (`wallpaper` setting).

## 2. The five wallpaper types

The `type` key in `wallpaper.cfg` decides where the pixels come from:

| Type     | Source                                                     |
|----------|------------------------------------------------------------|
| `scene`  | a real Godot scene instanced behind the editor (preferred) |
| `panel`  | flat color / gradient / blurred border panel - no files    |
| `image`  | a fixed image file                                         |
| `video`  | a looping video file (`.ogv`, Ogg Theora)                  |
| `shader` | an animated `canvas_item` shader (use `TIME`)              |

When a folder has a `wallpaper.tscn` and no `type` is given, `scene` is
assumed. Broken wallpapers fall back to a plain dark panel.

## 3. Creating a new wallpaper

### A. Scene wallpaper (preferred - real UI nodes)

The fully featured form: any scene you can build in Godot, instanced
full-rect behind the editor.

1. Create the folder, e.g. `assets/wallpapers/my-scene/`.
2. Build `wallpaper.tscn` - root should be a `Control` (e.g. a `Panel`
   with layered styleboxes; non-Control roots get wrapped). Look at the
   bundled `crimson-glow/wallpaper.tscn`: a dark red base Panel with a
   second border-glow stylebox (`border_blend = true` + shadow for the
   blur) on top.
3. Add an optional `wallpaper.cfg` guide:

```ini
[wallpaper]
name="My Scene"
type="scene"
scene="wallpaper.tscn"
description="What it looks like"
```

Notes:
- The root (or wrapper) is forced to full-rect and `mouse_filter =
  IGNORE`, so it never blocks the editor UI.
- Animated content works (Tween / shader inside the scene).
- The cfg is only a GUIDE for names / descriptions - the actual visuals
  live in the scene, so ANY node type is supported.

### B. Panel wallpaper (no files besides the cfg)

1. Create the folder, e.g. `assets/wallpapers/my-panel/`.
2. Add a `wallpaper.cfg`:

```ini
[wallpaper]
name="My Panel"
type="panel"
color="#101018"          ; solid background color
; color2="#1a1030"       ; optional: second color -> vertical gradient
; border_color="#c96a70" ; optional: colored border ring
; border_width=56        ; border thickness in px (4 - 240)
; border_blur=44         ; glow / blur around the border in px (0 - 120)
```

- `color` alone: flat background.
- `color` + `color2`: vertical gradient.
- `color` + `border_color` (+ width / blur): panel with a soft glowing
  border ring (rounded corners, blended edges) - this is how a
  "crimson glow"-style look is done without a scene.

### C. Image wallpaper

```ini
[wallpaper]
name="My Image"
type="image"
image="bg.png"
```

Put `bg.png` in the wallpaper folder (png / jpg / webp). The image is
stretched over the screen (independent of its resolution).

### D. Video wallpaper

```ini
[wallpaper]
name="My Video"
type="video"
video="bg.ogv"
```

Videos must be `.ogv` (Ogg Theora - Godot's built-in format; convert
with e.g. `ffmpeg -i in.mp4 -c:v libtheora -q 8 -c:a libvorbis bg.ogv`).
The video loops and stretches over the screen. Keep files small:
they are decoded while the editor runs.

### E. Shader wallpaper

```ini
[wallpaper]
name="My Shader"
type="shader"
shader="bg.gdshader"
```

`bg.gdshader` must be a `canvas_item` shader (`shader_type canvas_item;`).
Use the built-in `TIME` uniform for animation. It is applied to a
full-screen ColorRect, e.g.:

```glsl
shader_type canvas_item;
uniform vec3 top_color : source_color = vec3(0.06, 0.06, 0.09);
uniform vec3 bottom_color : source_color = vec3(0.16, 0.05, 0.07);
void fragment() {
    COLOR = vec4(mix(top_color, bottom_color, UV.y), 1.0);
}
```

## 4. General rules

1. One wallpaper per folder; the folder name is the id, the cfg `name`
   is the display name (defaults to the folder name).
2. File paths inside the cfg are RELATIVE to the wallpaper folder.
3. The shipped reference wallpaper is `crimson-glow` (scene type) - a
   real Panel UI scene; its cfg only guides the display name.
4. The dim overlay always sits between the wallpaper and the editor UI,
   so readability is guaranteed for every type.
