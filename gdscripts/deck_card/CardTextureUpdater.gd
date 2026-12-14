# CardTextureUpdater.gd

class_name CardTextureUpdater
extends RefCounted


static func update(card, data:Dictionary) -> void:

        _update_thumbnail(card, data)

        _update_attribute(card, data)

        _update_race(card, data)

        _update_level_rank_icon(card, data)

        _update_pendulum_icon(card)



static func _update_thumbnail(card, data:Dictionary) -> void:

        card.card_thumbnail.texture = CardThumbnailLoader.get_texture(data.id)



static func _update_attribute(card, data:Dictionary) -> void:

        if CardTypeHelper.is_spell(data.type):

                card.attribute.texture = (
                        CardTextureMaps.ATTRIBUTE_TEXTURES["SPELL"]
                )

                return


        if CardTypeHelper.is_trap(data.type):

                card.attribute.texture = (
                        CardTextureMaps.ATTRIBUTE_TEXTURES["TRAP"]
                )

                return


        # data.attribute is an integer bit flag - map it back to its
        # name ("Earth", "Dark", ...) and then to the texture key
        # ("EARTH", "DARK", ...).
        var attr_key = SearchMaps.ATTRIBUTE_MAP.find_key(int(data.attribute))

        if attr_key != null and attr_key is String:

                var tex_key := str(attr_key).to_upper()

                if CardTextureMaps.ATTRIBUTE_TEXTURES.has(tex_key):

                        card.attribute.texture = (
                                CardTextureMaps.ATTRIBUTE_TEXTURES[tex_key]
                        )



static func _update_race(card, data:Dictionary) -> void:

        # data.race is an integer bit flag - map it back to its name
        # ("WingedBeast", "DivineBeast", ...) and convert camelCase to
        # the SNAKE_CASE texture keys ("WINGED_BEAST", "DIVINE_BEAST", ...).
        var race_key = SearchMaps.RACE_MAP.find_key(int(data.race))

        if race_key != null and race_key is String:

                var tex_key := _camel_to_snake_upper(race_key)

                if CardTextureMaps.RACE_TEXTURES.has(tex_key):

                        card.race.texture = (
                                CardTextureMaps.RACE_TEXTURES[tex_key]
                        )


## "WingedBeast" -> "WINGED_BEAST", "Spellcaster" -> "SPELLCASTER"
static func _camel_to_snake_upper(text: String) -> String:

        var out := ""

        for i in text.length():

                var ch := text[i]

                if ch == ch.to_upper() and i > 0 and text[i - 1] != "_":

                        out += "_"

                out += ch.to_upper()

        return out



static func _update_level_rank_icon(card, data:Dictionary) -> void:

        if CardTypeHelper.is_xyz(data.type):

                card.level_rank_icon.texture = (
                        CardTextureMaps.RANK_TEXTURE
                )

        else:

                card.level_rank_icon.texture = (
                        CardTextureMaps.LEVEL_TEXTURE
                )



static func _update_pendulum_icon(card) -> void:

        card.pendulum_icon.texture = (
                CardTextureMaps.PENDULUM_TEXTURE
        )
