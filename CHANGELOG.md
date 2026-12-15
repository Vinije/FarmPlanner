# Farm & Travel Advisor

## v0.3.0

### Stand-alone: no more required addons
- **LootInsight and Forever Item Finder are no longer needed.** All spawn, drop, level, vendor, gathering and item name data now ships with the addon.
- The bundled data is rebuilt from the installed **ForeverDB** addon, including its community drop tables:
  - Dungeon and raid boss loot, measured by Forever players.
  - Rare elite and rare loot, matched by creature id.
  - Open-world drops and quest item drops, matched to creatures by name.
  - New vendors, mob levels and item names.
- Baked spawn rows that only pointed to another creature (and were ignored by the addon) now carry real positions.
- Drop sources are ranked by quality: boss loot, then ForeverDB's measured sources, then community counts, then the earlier baked data, then quest items.

### New features
- **Pit stop:** when your bags are almost full, the addon offers a trip to the nearest friendly vendor and then returns you to your farming area.
- **Best Gold/hour and Best XP/hour:** discovery mode ranks farming circuits by expected gold and by experience per hour.
- **Shopping list and Farm Mats:** the **Farm Mats** button in the profession window adds the missing reagents to your shopping list, with a goal tracker in the HUD that tells you when the target is reached.
- **`/farm craft [count] <item>`:** adds the reagents of the recipe that makes an item to the shopping list, using the bundled recipe database (2,300+ recipes).

### Prices and economy
- **Bundled auction house snapshot** (EU and US) for about 7,500 items. It is used when Auctionator or TSM are not installed, and never values an item below its vendor sell price.
- **Farm or buy** now compares farming, buying and **crafting** (reagent cost per item).
- Gold per hour estimates work out of the box on the bundled prices.

### Better data
- **Gathering:** about 2,700 additional herb, ore and skinning points, plus herbs and ores that were missing.
- **Rare loot** now appears in drop searches.
- Roughly 1,900 more item sources than before (about 20,500 drop entries for 7,100 items).

### Other changes
- Removed leftover mentions of LootInsight and Forever Item Finder from the settings, tooltips, messages and documentation.
- `tools/build_data.py` was rewritten to merge ForeverDB: `python tools/build_data.py [path to ForeverDB\Data]`. The run is repeatable and never drops existing data.
- New and updated automated tests for the planner, shopping list, prices and recipes.

### Credits
- Data from ForeverDB.net (https://foreverdb.net).
- Community drop counts: Forever Drop Tables contributors, https://github.com/valcheffnet/DropTables (CC BY-SA 4.0).
- Earlier baked data derived from Forever Item Finder (GPL-3.0).
