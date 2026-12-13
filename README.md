# Farm & Travel Advisor

**Search an item, see where to get it, and get guided there step by step.**

Farm & Travel Advisor is a World of Warcraft Forever addon for people who farm and travel. (In the game files the addon folder, the `.toc` file and the `/farmplanner` command keep the short name `FarmPlanner`.) Instead of guessing which mobs drop what, you choose what you need and it shows the places with the highest density of useful spawns, plus the nearest vendor that sells it, the best herb and ore spots, and a live session tracker with gold per hour.

![Main window](docs/screenshots/main-window.png)

## Features

- **Search any item or reagent**, by zone or across the whole world ("Anywhere").
- **Best farming areas** per item: up to three circular areas where the most useful spawns are packed together, with the mobs, their levels and their drop chances.
- **Vendors**: the nearest vendors that sell the item, sorted by distance from you (Alliance/Horde aware).
- **Gathering**: herb nodes, mining veins and skinnable beasts, shown as areas in the same list.
- **Mob filters**: level range ("My level -3 / +2"), hide elites, hide unknown levels, creature type, and No casters / Melee only (for example a mage farming melee humanoids).
- **Map preview and zone background**: the zone map is drawn inside the addon with all results on it. Click a marker to select it.
- **Journey**: pick an item, choose an area or a vendor and press **Navigate**. A small panel on your screen (top centre by default) guides you through the way (hearthstone, flight paths, boats, zeppelins, riding) one step at a time, with the distance and direction to the next point, a waypoint for each step and Back / Next buttons; it can also show all steps as a list. When you arrive, the farming session starts by itself (or press **Start session** whenever you like). Everything about it is a setting: on or off, one step or list, position (sliders or drag), size, opacity, lock, hints, next-step preview, whether to set the map waypoint and whether to move on automatically (Settings > Journey).
- **Show on the world map**: areas are drawn on the real world map (**Show on map**); the current journey step sets a waypoint (TomTom arrow if installed, otherwise the built-in map pin).
- **Farming session HUD**: the session starts automatically when your journey ends at the area, or manually with **Start session**. It tracks time, XP and XP/hour, farmed items, items per hour, and gold (looted coin plus vendor value of items) with gold per hour. Sessions are saved to a history, which the **Session history** button (or `/farm history`) shows with time, drops, XP and gold and their rates per hour. Click a session to see where it happened in the main view (the history window stays open), or press **Navigate there** to go back. Sessions saved before this feature only show their zone and item.
- **Suggestions**: written advice about the mob levels in an area and the best drop spot overall.
- **Efficiency ranking**: areas are ordered by estimated items per hour (spawn density, respawn, elites and how fast one player can clear them), not just by chance per kill. Your own saved sessions show up as "You measured ~N/h here".
- **Route and warnings**: the selected area has a walking loop through its spawns, which you can draw on your **minimap** (the cogwheel button in the window corner, or `/farm minimap`: colour, thickness, opacity, stop dots, round or square minimap). It can also be drawn on the world map and the preview, both off by default. The Map areas category changes how areas are drawn (fill opacity, outline, labels, colour mode). Warnings for elites and mobs far above your level are shown in the details.
- **Farm or buy**: the item's price (Auctionator or TSM if installed, otherwise the vendor sell price) and what farming is worth per hour.
- **Travel tab**: the fastest way to any town, flight point, dungeon or raid entrance (including the Forever-only dungeons such as The Drowned City), zone, or a pin you drop on the map. It opens on the area you selected on the Farm tab (or tells you that nothing is selected), and always shows a map: the pin, the chosen farm area, or just the zone. It combines your hearthstone, flight paths, boats, zeppelins, the Deeprun Tram and riding, and shows the alternatives. Flight points you open in game are learned exactly; the built-in list and all times are approximations. You can pick where your hearthstone is bound (to see what rebinding would give you) and tick the teleport spells you have (mage, druid, shaman); they are ticked automatically when the spell is known. Spell reagents are not checked.
- **Favourites, recent items, `/farm <item>` and tooltips**: quick access, plus a "farm here" line on item tooltips (hold Shift on an item once to look it up).
- **Honest numbers**: drop chances come from your own kills, with a database estimate as a starting point. Anything unverified is clearly marked. Items per hour are estimates built on assumed respawn times and clear speed.
- **Busy spinner**: a spinner and a short label in the window title bar show while a search or best-spot lookup is still calculating.
- **Minimap button** that also shows up in the One For All list.

## Requirements

- WoW Forever client (Interface 16001).
- [LootInsight](https://www.curseforge.com/wow) 3.x, which provides the Forever spawn and drop data and records your kills. Without it only vendor and gathering search work.
- Optional: [TomTom](https://www.curseforge.com/wow/addons/tomtom) for the navigation arrow.
- Optional: [Shortest Path Forever](https://www.curseforge.com/wow/addons/shortest-path-forever) (GPL-3.0, by cjber) to draw the real walking path of the current journey step on the minimap and the world map (Settings > Route > Walking path of the journey). Nothing of its data is copied; the addon only asks it for the path.

## Installation

1. Download the latest release and extract the `FarmPlanner` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Make sure LootInsight is installed and enabled.
3. Log in (or `/reload`) and type `/farm`.

## Quick start guide

### 1. Choose a zone

Open the window with `/farm`, `/fp` or the minimap button. The zone box (top left) is a search drop-down: click it and pick a zone or **\* Anywhere (all zones)**, or skip it and just search an item to cover the whole world. The zone map appears as the window background.

![Choosing a zone](docs/screenshots/01-zone.png)

### 2. Choose the item

Type in the search box above the map: matches appear in a drop-down (Enter picks the first one). You do not need to choose a zone first; without one the whole world is searched. The drop-down next to the box narrows the matches to **Herbs**, **Ore / mining**, **Skinning**, **Vendor-sold**, **Favourites** or **Recent** items; with a category chosen, clicking the box lists them without typing.

![Choosing an item](docs/screenshots/02-item.png)

### 3. Read the results

The large map shows every result, plus the walking route of the selected area (a white loop starting at the green dot). Result buttons sit below it:

- **blue**: vendors, nearest first (`Vendor: Name (67 yd)`)
- **yellow**: drop areas (`D: Zone 5%`)
- **purple**: gathering areas (`G: Zone`)
- **green**: the selected one

Click a row or a marker to see the details on the right: mobs, levels, drop chances and a written suggestion for which character level suits the area. The white dot on the preview is you.

![Results and map preview](docs/screenshots/03-results.png)

### 4. Filter the mobs

Use the filters in the right column to plan what you can actually kill: mob level range, creature type, No casters / Melee only, hide elites and hide unknown levels. The area size button (S / M / L) changes how large a farming area is.

![Filters](docs/screenshots/04-filters.png)

### 5. Show it on the map and navigate

- **Show on map** opens the world map with the areas drawn on it.
- **Navigate** starts a journey to the selected area or vendor (see below).
- **Start session** starts counting a farming session right now, without travelling.
- **Clear** removes the marks and the waypoint.

![World map overlay](docs/screenshots/05-worldmap.png)

### 6. Farm with the session HUD

When your journey to a drop or gathering area ends, the session starts and the HUD opens (or press **Start session** to count from now, or **Start now** on the HUD while it is waiting). The HUD shows time, farmed items and rate, XP and gold per hour. Use **Pause / Resume**, **Stop** (saves the session and prints a summary) or **Hide**. Show or hide it again with the **Session HUD** button or `/farm hud`.

![Session HUD](docs/screenshots/06-hud.png)

## Slash commands

| Command | What it does |
| --- | --- |
| `/farm`, `/fp`, `/farmplanner` | Open or close the window |
| `/farm <item name or link>` | Open the window on that item, searching the whole world |
| `/farm go <item>` | No window: find the most efficient place for the item and start a journey there |
| `/farm route <place>` | Fastest way to a town, flight point, dungeon or zone (hearthstone, flight paths, boats, riding), as a journey |
| `/farm journey` | Show or hide the journey panel, and list its steps in chat |
| `/farm next` / `/farm back` | Move to the next / previous step of the journey |
| `/farm stopjourney` | Cancel the journey |
| `/farm start` | Start a farming session for the selected item and area now |
| `/farm travel` | Open the Travel tab |
| `/farm minimap` | Open the settings page (categories: Route, Map areas, General) |
| `/farm route debug` | Print what the travel planner sees: bind location, known teleports, node positions |
| `/farm fav <item>`, `/farm recent` | Toggle or list favourites, list recent items |
| `/farm tooltip` | Turn the "farm here" line on item tooltips on or off |
| `/farm help` | List the commands |
| `/farm hud` | Show or hide the session HUD |
| `/farm stop` | Stop the current session |
| `/farm history` | Open the session history window (`/farm history chat` prints the last 5 in chat) |
| `/farm clear` | Remove map marks and the waypoint |
| `/farm export` | Save the kills and drops LootInsight recorded (and the vendor stock you have seen) so they can be merged into the shipped data; then `/reload` (see below) |
| `/farm where` | Print your map id, coordinates and known spawn count (for checking data) |
| `/farm path` | Print why the walking path is or is not drawn (Shortest Path Forever found, settings, journey step, last answer) |
| `/farm debug` | Print what data the addon found (useful for bug reports) |

## How the numbers work

- **Spawn positions, levels and drop lists** come from LootInsight's Forever database.
- **Your own kills** (recorded by LootInsight) give the real drop rate once a mob has 5 or more kills.
- **Before that**, the starting estimate comes from the Forever Item Finder database (Classic percentages, shown as `~x% (database)`). Mobs that only appear in a reference list are shown as `unverified` with a very low chance.
- **Vendors, herb and ore nodes, skinning and item names** are generated from the Forever Item Finder data (see below).
- **Mob type and caster/ranged flags** come from what you have targeted or moused over, otherwise they are guessed from the mob name.

Gold counts looted coin plus the vendor sell price of looted items. Fishing is not supported because no data source maps fishing pools to items.

## Code layout

Everything hangs off one shared table, `FP` (the second value every file receives), and files load in the order of `FarmPlanner.toc`. Dependencies between modules are resolved at run time by name, so a module can call another without caring which loaded first.

| Folder / file | Role |
| --- | --- |
| `Core/` | Start-up and shared services: `Meta.lua` (name), `Jobs.lua`, `Spinner.lua` (time-sliced background jobs and the busy spinner), `DB.lua` (the only code that touches the saved variable: defaults, versioning, migrations), `Compat.lua` (game APIs that differ between clients), `Units.lua` (yards or meters), `Main.lua` (slash commands, minimap button, loader) |
| `Data/` | Generated data (vendors, gathering, drops, mob levels, item names, shipped evidence); never edited by hand |
| `World/` | World data access: `Data.lua` (spawns, drop rates), `Vendors.lua` (vendors and their stock), `Gather.lua` (herbs, ore, skinning), `Export.lua` (`/farm export`) |
| `Farm/` | Farming: `Planner.lua` (finding and ranking areas), `Plan.lua` (favourites, price comparison, tooltips), `Session.lua` (sessions, the HUD, their history data) |
| `Travel/` | Getting there: `Nav.lua` (the navigation provider: Shortest Path Forever or built-in), `Travel.lua`, `TravelData.lua` (travel graph and shortest-route search), `Journey.lua` (steps, waypoints, arrival), `Paths.lua` (real walking paths and loops from Shortest Path Forever) |
| `Map/` | Maps: `Map.lua` (world map overlay), `MapArt.lua` (zone map drawing), `RouteView.lua` (minimap route display) |
| `UI/` | The windows: `State.lua`, `Layout.lua` (every position and size), `Widgets.lua`, `Format.lua`, `Details.lua`, the farm tab (`Preview.lua`, `Search.lua`, `Filters.lua`, `Results.lua`), `TravelUI.lua`, `Settings.lua`, `History.lua`, `JourneyHud.lua`, `Sections.lua`, and `Window.lua` (the window frame, tabs and the public `UI.*` functions, loaded last) |

To add a setting, add one line to its category in `UI/Settings.lua`. To add saved data, add the table to `DB.lua` (and a migration if the shape of old data changes). To add a farm-tab widget, put its position in `UI/Layout.lua` and build it in the matching `UI/*.lua`.

## Tests

```
pip install lupa
python tests/run.py          # all tests
python tests/run.py travel   # files whose name contains "travel"
```

The tests run the real addon files in a Lua 5.1 interpreter (the version WoW uses) with stand-ins for the game API (`tests/stubs.lua`) and a small fake world (`tests/fixtures.lua`). They cover the planner, the travel routes, the saved-variable migrations and the window's workflows (opening, searching, drop-downs, sessions, tabs). They check logic and wiring, not how things look. CI runs them before packaging a release.

## Updating the bundled data

The files in `Data/` are generated. After Forever Item Finder updates, regenerate them:

```
python tools/build_data.py [path/to/ForeverItemFinder/Data/Items.lua]
```

Review the diff, commit and release. The build of the source data is recorded in each generated file's header.

To add real kills and drops on top of that baseline, record them in game and merge them:

```
/farm export, then /reload                  (in the game)
python tools/import_evidence.py [file] [name]
```

This stores the evidence in `tools/evidence/<name>.txt` and rebuilds `Data/Evidence.lua` from every file there (kills and drops of all contributors add up; importing the same name again replaces that file). The shipped evidence is added to the player's own recorded kills when rates are calculated.

The icons in `Media/` are exported from the full-size masters in `tools/art/` with `python tools/build_icons.py`.

## Troubleshooting

- **The zone list is empty:** LootInsight is missing or disabled. Run `/farm debug`.
- **No chance numbers for a mob:** you have no kills of it yet, so only the estimate is shown.
- **Something looks wrong on the map:** run `/farm where` on a spot where you know the mob stands and open an issue with the output.
- **Lua errors:** enable `/console scriptErrors 1` and include the message in your report.

## Credits and licence

Farm & Travel Advisor is released under the **GNU GPL v3** (see `LICENSE`).

- Vendor, gathering, drop-chance, level and item-name data are derived from [Forever Item Finder](https://www.curseforge.com/wow) (GPL-3.0).
- Spawn and drop lists come from [LootInsight](https://www.curseforge.com/wow), which in turn uses public Wowhead Forever captures.
- Optional walking paths: [Shortest Path Forever](https://github.com/cjber/shortest-path-forever) (GPL-3.0-or-later), used through its public API only.
- Minimap button: LibStub, CallbackHandler, LibDataBroker and LibDBIcon.

Issues and pull requests are welcome.
