extends Node
func _ready() -> void:
        print("[x] pics setting: ", AppSettings.get_setting("pics_path", ""))
        print("[x] loader path: ", CardThumbnailLoader.get_pics_path())
        for code in [8692301, 71616908, 55610199]:
                var path := "%s/%d.jpg" % [CardThumbnailLoader.get_pics_path(), code]
                print("[x] code ", code, " file exists: ", FileAccess.file_exists(path))
                var tex := CardThumbnailLoader.get_texture_small_blocking(code)
                print("[x]   blocking -> ", tex != CardThumbnailLoader.DEFAULT_TEXTURE,
                                " has_small: ", CardThumbnailLoader.has_small(code))
        get_tree().quit(0)
