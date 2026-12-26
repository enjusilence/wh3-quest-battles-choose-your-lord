# Quest Battles — Choose Your Lord

Send another army to fight a quest battle while your legendary lord holds the front.

1. Select the lord you want to send on the campaign map.
2. Open **Objectives** and choose a quest battle.
3. Check the lord’s name on the **Teleport** button. Hover to see the full name and cost, then click to send the army.

The original lord keeps the quest and its rewards. Dialogue and cutscenes may still feature that lord.

## Compatibility

This mod covers 303 mission records in Total War: WARHAMMER III 9.0.6. See the [Workshop description](workshop/description.txt) for the list of exclusions. Quests without a teleport option stay unchanged.

Use it in single-player campaigns only. Disable the mod before starting multiplayer because the game loads the database changes even when the script is inactive. Other mods that edit the same missions may conflict.

## Build and test

Use Python 3.9 or later to build the pack and Lua 5.1 to run the tests.

```sh
python package.py
python tests/check.py --lua lua5.1
```

The build downloads a [pinned missions table](https://github.com/Shazbot/WH3-Dump/blob/ca81f8b34baa6d0ae277197497ec29162ac58b41/db/missions_tables/data__.tsv) and verifies its SHA-256. For an offline build, pass `--table PATH` with that file. The pack in `release/` clears the `quest_character` field only for missions listed in [src/keys.lua](src/keys.lua).

Tests run the Lua script from the built pack against simulated campaign events for all 303 supported and 11 excluded mission records. Mission generation, battles and rewards still need in-game testing.
