# Farm & Travel Advisor

## v4.1.0

## TODO Lists
- **Quest objectives:** Shift-clicking a quest link from the **Quest Log** (not the Questie Tracker) imports its item requirements and remaining non-item objectives directly into a TODO list. Unresolved item/object objectives are preserved instead of dropped, with fallback support for Classic quest log APIs (`GetNumQuestLogEntries`, `GetQuestLogTitle`, `GetQuestLogLeaderBoard`) and both `Name: X/Y` and `X/Y Name` objective formats
- **Automatic Farm Mats:** craftable items with no direct drop, vendor, or gathering source now display their profession, required skill, reagents, and nearest recipe vendor (`Recipe:`, `Pattern:`, `Plans:`, `Formula:`, `Schematic:`). The **Farm Mats** button covers all craftable items on a TODO list (`Farm Mats (<N> items)`), disables as **Already on list** once all combined reagents are queued, and pairs with a **Go to Vendor** shortcut that opens the NPCs view for the recipe vendor
- **Dropdown & editor improvements:** added a confirmation-prompted trash/delete button (matching Session History) next to each TODO list in the dropdown, stopped auto-creating an empty default `"Farm list"` when switching to TODO Lists mode or deleting the last list, and auto-focused the **Add** input when opening a new empty list
- **Details panel:** restored the dynamic scrollbar on the details panel with automatic text-width reflow when content overflows

## Data update
- **Dungeons and raids:** about 250 bosses and about 170 trash mobs (single creatures and named groups from the dungeon journal) from 34 dungeons and raids are placed at their outdoor instance entrances in `SpawnData.lua` and `DungeonData.lua`, merging entrance locations from `TravelData.lua` and `LootInsight` (`DungeonDatabaseData.lua` / `ZoneTravelData.lua`) alongside trash mob drop mappings from `LootCodex`
- **CMaNGOS `classic-db` backfill:** added `npc_vendor` and `creature_template` SQL dump backfills to fill in missing `(item, vendor)` links as well as creature level and rank data without overriding ForeverDB measurements
- **Quest world objects:** parsed world-object quest spawns from `QuestQuestie.lua`, decoded their base-36 coordinates, and matched them by name against `SearchNames.lua` and known items to populate `GatherData.lua` (`objects`, `nodes`, and `names` with category `"quest"`)
- **Recipes and market prices:** refreshed profession recipes in `RecipeData.lua` (product ID, profession, skill level, yield, and reagent lists) and regional auction house snapshots in `MarketData.lua`

## Commands
- `/farm <item name or link>` — search for an item across the world, or import a quest/recipe/spell link directly into a TODO list
- `/farm go <item>` — find the best farming area for an item without opening the window and start navigation
- `/farm start` — start a farming session at the currently selected area
- `/farm craft [qty] <item>` — add the reagents needed to craft `<qty>` (default `1`) of `<item>` to your active farm list
- `/farm need [qty] <item>` — add `<qty>` (default `1`) of `<item>` to your active farm list
- `/farm fav [item]` — toggle `<item>` as a favourite, or list all saved favourites
- `/farm recent` — list recently searched items
- `/farm tooltip` — toggle FarmPlanner lines in item tooltips on or off
- `/farm minimap` / `/farm routeview` — toggle the route view overlay
- `/farm lists` — open the farm window on the **TODO Lists** tab
- `/farm list` — print the items and progress on your active farm list
- `/farm list new <name>` — create a new farm list and set it as active
- `/farm list use <name>` — switch your active farm list to `<name>`
- `/farm list rename <name>` — rename the active farm list
- `/farm list fav [name]` — toggle favourite status on the named list (or active list)
- `/farm list remove <item>` — remove `<item>` from the active farm list
- `/farm list delete <name>` — delete the named farm list
- `/farm list clear` — remove all items from the active farm list
- `/farm profdebug` — print debug info for profession/crafting frame hooks and reagent detection

## v4.0.1

## Data update
- **Dungeons and raids:** about 250 bosses and about 170 trash mobs (single creatures and named groups from the dungeon journal) from 34 dungeons and raids are placed at their instance entrance on the outdoor map, so searching an item they drop marks the entrance ("(Deadmines dungeon entrance)"), shows the boss and trash cards with 3D previews and their drops, and Navigate guides you to the entrance. The addon draws no dungeon maps. No source has trash spawn positions, and drop rates are modest defaults. Instances without a known entrance (for example Naxxramas) are not included
- **Drop pairs:** drop counts and rates updated (about 3,000 lines of drop data changed)
- **Market prices:** auction house prices refreshed for all regions
- **Gathering and skinning:** herb, ore and skinning nodes and rates updated
- **NPCs, vendors and spawns:** NPC, vendor and spawn data updated, a few new vendor entries
- **Mobs:** mob levels updated
- **Recipes and item names:** recipe data refreshed, new item names added

## v4.0.0

## UI redesign
- window redesigned: Items / Farm Lists / NPCs tabs in the header, filter pills in the search row (item kind, mob level, hide elites), rounded destination cards aligned to the map preview with a back/forward carousel for more than four results, rounded 3D mob cards with a gradient backdrop, a separated footer and a padded rounded danger bar, a stats box, and your average rate for the area
- new window border and gold-framed sections
- Mark on Map, Navigate and Start/Stop Session are now icon-only buttons (tooltips explain them) placed at the bottom of the details column; the session start button can also stop a running session
- the map preview shows the revealed (explored) parts of the zone
- map preview legend on the left: a coloured square for Drop, Vendor, Skinning, Herbs and Mining; skinning, herb and mining areas now have their own colours
- the item type drop-down shows a coloured square per kind, a star for Favourites and nothing for Recent, and grows to fit its text
- search boxes show a magnifier icon
- a minimap button opens the planner (left-click) or clears map marks (right-click); it can be hidden in Settings > General

## Map areas
- smooth, curved area borders with an optional glow
- new settings for the area fill and border colour, border thickness and glow; defaults: automatic colours, 10% fill opacity, 2px border, glow off, outline on (existing profiles keep their saved values)

## Changes
- mobs with an unknown level are always hidden; the "Hide unknown" filter was removed
- all colours, textures, icons and the addon version are now defined in one place each (`UI/Theme.lua` and `Core/Meta.lua`)

## Data update
- **Drop pairs**
- **Mobs**
- **Skinning rates**


## v3.1.1

## Bug fixes
- when switching between All Sources/Mining/Herbs and Skinning modes the destination cards and mob previews in detail did not show skinning rate, drop rate or gathering without rate

## UI improvements
- displaying more destination cards below the map preview
- session start button added next to navigate button in details, possibility to stop session from details tab when running
- window redesigned: Items / Farm Lists / NPCs tabs in the header, filter pills in the search row (item kind, mob level, hide elites, hide unknown), new destination cards with a back/forward carousel for more than four results, a stats box and danger bars on the mob cards, text action buttons and your average rate for the area

## Data update
- **Drop pairs**
- **Mobs**
- **Skinning rates**