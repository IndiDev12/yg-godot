# ban_menus.gd - BAN LIST MENUS section split out of DeckEditor.gd (R50).
# Populates the deck / search status bar ban list menus, keeps their
# checkmarks in sync with BanListManager and refreshes the ban badges on
# every grid. All node references go through the DeckEditor root.
class_name EditorBanMenus
extends RefCounted

var view: DeckEditor


func _init(v: DeckEditor) -> void:
        view = v


func _wire_ban_menus() -> void:
        for node_path in [
                view.DECK_STATUS_PATH + "/MenuButton2",
                view.SEARCH_STATUS_PATH + "/MenuButton2",
        ]:
                var menu := view.get_node_or_null(node_path) as MenuButton
                if menu == null:
                        continue
                _populate_ban_menu(menu)

        # apply the persisted list to the menus once at startup
        _on_ban_list_changed(BanListManager.current_list)


func _populate_ban_menu(menu: MenuButton) -> void:
        var popup := menu.get_popup()
        popup.clear()
        popup.add_radio_check_item("(No ban list)")
        for list_name in BanListManager.available_lists:
                popup.add_radio_check_item(list_name)
        _update_ban_menu_checks(menu)
        if not popup.id_pressed.is_connected(_on_ban_menu_id_pressed):
                popup.id_pressed.connect(_on_ban_menu_id_pressed.bind(menu))


func _on_ban_menu_id_pressed(id: int, menu: MenuButton) -> void:
        var list_name := ""
        if id > 0 and id - 1 < BanListManager.available_lists.size():
                list_name = BanListManager.available_lists[id - 1]
        BanListManager.set_current_list(list_name)


func _on_ban_list_changed(list_name: String) -> void:
        # refresh every menu's checkmarks
        for node_path in [
                view.DECK_STATUS_PATH + "/MenuButton2",
                view.SEARCH_STATUS_PATH + "/MenuButton2",
        ]:
                var menu := view.get_node_or_null(node_path) as MenuButton
                if menu != null:
                        _update_ban_menu_checks(menu)

        # refresh badges on deck grids + search grid
        if view.panels != null and view.panels.has_method("refresh_ban_tags"):
                view.panels.refresh_ban_tags()
        _refresh_search_grid_tags()

        # ban limits changed -> availability of search result cards changed
        if view.search_grid != null and view.search_grid.has_method("refresh_availability"):
                view.search_grid.refresh_availability()

        # re-run the search so ban list filters apply to the results
        if view.search_box != null and view.search_box.has_method("refresh_search"):
                view.search_box.call("refresh_search")


func _update_ban_menu_checks(menu: MenuButton) -> void:
        var popup := menu.get_popup()
        var current := BanListManager.current_list
        for i in popup.item_count:
                var item_text := popup.get_item_text(i)
                var is_current := (i == 0 and current == "") or (item_text == current and current != "")
                popup.set_item_checked(i, is_current)


func _refresh_search_grid_tags() -> void:
        if view.search_grid == null:
                return
        var flow = view.search_grid.get("h_flow_container")
        if flow == null or not flow is HFlowContainer:
                return
        for child in flow.get_children():
                if child.has_method("refresh_ban_tag"):
                        child.refresh_ban_tag()
