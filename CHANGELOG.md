# Farm & Travel Advisor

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
