# Farm & Travel Advisor

## v3.0.0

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
- **Session history:** every row has a trash button to delete a saved session (with a confirmation).
- **Remembered selections:** each search mode (Items, Farm lists, NPCs) keeps its item, NPC, list, zone and selected area when you switch to another mode and back.
- **Skinning chances:** searching in Skinning mode now uses the real skinning chance (for example Rugged Leather from Child of Tortolla about 46%, not its 8% normal drop), and the details list the chance per creature. Skinnable creatures missing from ForeverDB were added from LootCodex.
- **Result cards:** the drop chance sits next to the area name and the second line shows the travel estimate ("about 5 min away"); the estimate is no longer repeated at the bottom of the details. Mob preview cards are taller and no longer repeat the item name.
- **NPC previews:** an NPC has its own large, centred model preview; creature models keep the same look every time you load an area.
- **NPCs mode:** search vendors, trainers, quest givers and creatures by name (type at least two letters). The zone box is disabled; the details show only the NPC's roles, zone and coordinates, level (creatures), the quests it offers, and Navigate. Data comes from the new `Data/NpcData.lua`, baked from ForeverDB by `tools/build_data.py`.
- **Professions window:** Farm Mats / New list buttons add the reagents missing from your bags (asks how many crafts); the details show what is in your bank and update live as you loot.
- **Pit stop:** when your bags are almost full, the addon offers a trip to the nearest friendly vendor and then returns you to your farming area.
- **Search modes:** a drop-down with an icon per mode sits next to the search box and replaces the Farm List and Lists buttons. **Items** is the normal search; **Farm lists** searches your lists; **NPCs** searches vendors, trainers, quest givers and creatures.
- **Farm lists:** create several named lists, favourite them, search them (by name or by an item inside), rename, delete, and add or remove items. Selecting a list shows its plan; the pencil edits it in the details panel and the check mark saves it. The old shopping list becomes your first farm list. The plan has stops ordered by distance: closest vendor for items you can buy, farming spots for the rest, with the time at each stop. Navigate is now "Plan farm list" in that mode. Slash commands: `/farm list [new | use | rename | fav | delete | remove | clear]`.
- **Automatic next stop:** press Navigate on a stop of the farm list plan and finishing it moves you on. The next stop is planned from where you are and navigation starts by itself, until the list is complete.
- **Mob cards:** a drop area shows a 3D preview of its mobs (by NPC id) with the searched item and its drop rate under each. A bar under every mob shows how dangerous it is for you: green (3+ levels lower), yellow (2 lower to your level), orange (1 to 3 higher), red (more). It replaces the Suggestion text, and the rest of the details is shorter.
- **Automatic area size:** the farming area drawn on the map is sized from the spawn points of the mobs (tight camps get small areas, scattered spawns get large ones), so the area size button is gone.
- **More drop data:** `tools/build_data.py` also merges LootCodex (per-creature drop rates, skipping the rare grey/white tail) and LootInsight (creature loot lists, only for creatures LootCodex lacks) when they are installed next to ForeverDB. Drop pairs went from about 20,000 to about 143,000.
- **Area shape:** areas are drawn as a cloud following their spawn points instead of a circle, on the preview and the world map. Markers show only the drop rate (white), the preview never draws the route, and result cards carry the area's number and colour.
- **Farm Mats:** the **Farm Mats** button in the profession window adds the missing reagents to your active farm list, with a goal tracker in the HUD that tells you when the target is reached.
- **`/farm craft [count] <item>`:** adds the reagents of the recipe that makes an item to the farm list, using the bundled recipe database (2,300+ recipes).

### Prices and economy
- **Bundled auction house snapshot** (EU and US) for about 7,500 items. It is used when Auctionator or TSM are not installed, and never values an item below its vendor sell price.
- **Farm or buy** now compares farming, buying and **crafting** (reagent cost per item).
- Gold per hour estimates work out of the box on the bundled prices.

### Better data
- **Gathering:** about 2,700 additional herb, ore and skinning points, plus herbs and ores that were missing.
- **Rare loot** now appears in drop searches.
- Roughly 1,900 more item sources than before (about 22,400 drop entries for 7,900 items), including gear that players saw drop from specific mobs.

### Credits
- Data from ForeverDB.net (https://foreverdb.net).
- Community drop counts: Forever Drop Tables contributors, https://github.com/valcheffnet/DropTables (CC BY-SA 4.0).
- Earlier baked data derived from Forever Item Finder (GPL-3.0).
