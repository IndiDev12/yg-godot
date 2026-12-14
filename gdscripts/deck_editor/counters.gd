# counters.gd - CARD TYPE COUNTERS section split out of DeckEditor.gd (R50).
# Wires the type badge / bar chart nodes and recomputes them whenever the
# deck changes. The badge / label / bar dictionaries stay on the DeckEditor
# root (shared state); the count labels themselves are owned by the status
# bars module and are reached through the root.
class_name EditorCounters
extends RefCounted

var view: DeckEditor

# scene path of the type counter box (moved from the root - single module)
const COUNTERS_PATH := "HSplitContainer/EditorWorkspace/HSplitContainer/HBoxContainer/CardsTypeCounter"

# order must match the CardTypesBadges / CardTypesBarChart child names
# (moved from the root - single module)
const TYPE_BADGES := [
        "Effect", "EffectPendulum",
        "Normal", "NormalPendulum",
        "Ritual", "RitualPendulum",
        "Fusion", "FusionPendulum",
        "Synchro", "SynchroPendulum",
        "Xyz", "XyzPendulum",
        "Link",
        "Spell", "Trap",
]


func _init(v: DeckEditor) -> void:
        view = v


func _wire_counters() -> void:
        var counters := view.get_node_or_null(COUNTERS_PATH)
        if counters == null:
                return
        counters.size_flags_vertical = Control.SIZE_EXPAND_FILL

        view.badge_nodes.clear()
        view.badge_labels.clear()
        view.bar_panels.clear()
        for type_name in TYPE_BADGES:
                var badge: CenterContainer = counters.get_node_or_null("CardTypesBadges/%s" % type_name)
                if badge != null:
                        view.badge_nodes[type_name] = badge
                        var label: Label = badge.get_node_or_null("Label")
                        if label != null:
                                view.badge_labels[type_name] = label
                var bar: Panel = counters.get_node_or_null("CardTypesBarChart/%s" % type_name)
                if bar != null:
                        view.bar_panels[type_name] = bar
                        # bars share the chart height through their stretch ratio
                        bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
                        bar.custom_minimum_size.y = 0.0

        _style_type_badge_labels()


## Type badge counters sit on top of colorful icons: give the count text a
## hard contrast outline that follows the theme brightness.
func _style_type_badge_labels() -> void:
        var dark := ThemeManager.is_dark()
        for type_name in view.badge_labels:
                var label := view.badge_labels[type_name] as Label
                if label == null:
                        continue
                label.add_theme_color_override("font_color", Color.WHITE if dark else Color.BLACK)
                label.add_theme_color_override("font_outline_color", Color.BLACK if dark else Color.WHITE)


func _on_deck_changed(main: Array[int], extra: Array[int], side: Array[int]) -> void:
        if view.panels == null or not view.panels.has_method("get_zone_counts"):
                return
        var counts: Dictionary = view.panels.get_zone_counts()

        # plain numbers only - the tooltip carries the meaning
        if view.main_count_label != null:
                var main_count := int(counts.get("main", 0))
                view.main_count_label.text = str(main_count)
                view.main_count_label.tooltip_text = "Main deck: %d / %d cards" % [main_count, DeckRules.MAIN_MAX]
                # orange while under the 40 card minimum, theme text color otherwise
                var col := ThemeManager.get_text_color()
                if main_count < 40:
                        col = Color(1.0, 0.62, 0.18) if ThemeManager.is_dark() else Color(0.72, 0.42, 0.03)
                view.main_count_label.add_theme_color_override("font_color", col)
        if view.extra_count_label != null:
                var extra_count := int(counts.get("extra", 0))
                view.extra_count_label.text = str(extra_count)
                view.extra_count_label.tooltip_text = "Extra deck: %d / %d cards" % [extra_count, DeckRules.EXTRA_MAX]
        if view.side_count_label != null:
                var side_count := int(counts.get("side", 0))
                view.side_count_label.text = str(side_count)
                view.side_count_label.tooltip_text = "Side deck: %d / %d cards" % [side_count, DeckRules.SIDE_MAX]

        _update_type_counters(main + extra)

        # deck changed -> availability of search result cards may have changed
        if view.search_grid != null and view.search_grid.has_method("refresh_availability"):
                view.search_grid.refresh_availability()


func _update_type_counters(deck_ids: Array) -> void:
        var counts := {}
        for type_name in TYPE_BADGES:
                counts[type_name] = 0

        for id in deck_ids:
                var data: Dictionary = CardDatabase.get_card_data(id)
                if data.is_empty():
                        continue
                var type_name := CardSorter.classify(int(data.get("type", 0)))
                if counts.has(type_name):
                        counts[type_name] = int(counts[type_name]) + 1

        for type_name in TYPE_BADGES:
                var count := int(counts.get(type_name, 0))
                var exists := count > 0

                # only types present in the deck are visible
                if view.badge_nodes.has(type_name):
                        (view.badge_nodes[type_name] as CenterContainer).visible = exists
                if view.badge_labels.has(type_name):
                        (view.badge_labels[type_name] as Label).text = str(count)
                if view.bar_panels.has(type_name):
                        var bar := view.bar_panels[type_name] as Panel
                        bar.visible = exists
                        # stretch ratio = card count: every visible bar expands to fill
                        # the chart height, proportional to its count
                        bar.size_flags_stretch_ratio = maxf(0.05, float(count))
