# FarmPlanner

**Pick a zone, pick an item, and FarmPlanner tells you where to get it, marks the area on your map and walks you there.**

FarmPlanner is a World of Warcraft Forever addon for people who farm. Instead of guessing which mobs drop what, you choose what you need and it shows the places with the highest density of useful spawns, plus the nearest vendor that sells it, the best herb and ore spots, and a live session tracker with gold per hour.

![Main window](docs/screenshots/main-window.png)

## Features

- **Search any item or reagent**, by zone or across the whole world ("Anywhere").
- **Best farming areas** per item: up to three circular areas where the most useful spawns are packed together, with the mobs, their levels and their drop chances.
- **Vendors**: the nearest vendors that sell the item, sorted by distance from you (Alliance/Horde aware).
- **Gathering**: herb nodes, mining veins and skinnable beasts, shown as areas in the same list.
- **Mob filters**: level range ("My level -3 / +2"), hide elites, hide unknown levels, creature type, and No casters / Melee only (for example a mage farming melee humanoids).
- **Map preview and zone background**: the zone map is drawn inside the addon with all results on it. Click a marker to select it.
- **Show on the world map and navigate**: areas are drawn on the real world map and a waypoint is set (TomTom arrow if installed, otherwise the built-in map pin).
- **Farming session HUD**: the timer starts automatically when you arrive in the area. It tracks time, XP and XP/hour, farmed items, items per hour, and gold (looted coin plus vendor value of items) with gold per hour. Sessions are saved to a history, which the **Session history** button (or `/farm history`) shows with time, drops, XP and gold and their rates per hour.
- **Suggestions**: written advice about the mob levels in an area and the best drop spot overall.
- **Efficiency ranking**: areas are ordered by estimated items per hour (spawn density, respawn, elites and how fast one player can clear them), not just by chance per kill. Your own saved sessions show up as "You measured ~N/h here".
- **Route and warnings**: the selected area shows a walking loop through its spawns on the world map, plus warnings for elites and mobs far above your level.
- **Farm or buy**: the item's price (Auctionator or TSM if installed, otherwise the vendor sell price) and what farming is worth per hour; trips chain a farm area with the nearest vendor.
- **Travel tab**: the fastest way to any town, flight point, zone or the selected farm area, combining your hearthstone, flight paths, boats, zeppelins, the Deeprun Tram and riding, with the alternatives. Flight points you open in game are learned exactly; the built-in list and all times are approximations. You can pick where your hearthstone is bound (to see what rebinding would give you) and tick the teleport spells you have (mage, druid, shaman); they are ticked automatically when the spell is known. Spell reagents are not checked.
- **Shopping list**: collect several items and let FarmPlanner pick the single best zone, then walk the stops with `/farm next`.
- **Favourites, recent items, `/farm <item>` and tooltips**: quick access, plus a "farm here" line on item tooltips (hold Shift on an item once to look it up).
- **Honest numbers**: drop chances come from your own kills, with a database estimate as a starting point. Anything unverified is clearly marked. Items per hour are estimates built on assumed respawn times and clear speed.
- **Minimap button** that also shows up in the One For All list.

## Requirements

- WoW Forever client (Interface 16001).
- [LootInsight](https://www.curseforge.com/wow) 3.x, which provides the Forever spawn and drop data and records your kills. Without it only vendor and gathering search work.
- Optional: [TomTom](https://www.curseforge.com/wow/addons/tomtom) for the navigation arrow.

## Installation

1. Download the latest release and extract the `FarmPlanner` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Make sure LootInsight is installed and enabled.
3. Log in (or `/reload`) and type `/farm`.

## Quick start guide

### 1. Choose a zone

Open the window with `/farm`, `/fp` or the minimap button. The zone box (top left) is a search drop-down: click it and pick a zone or **\* Anywhere (all zones)**, or skip it and just search an item to cover the whole world. The zone map appears as the window background.

![Choosing a zone](docs/screenshots/01-zone.png)

### 2. Choose the item

Type in the search box above the map: matches appear in a drop-down (Enter picks the first one). You do not need to choose a zone first; without one the whole world is searched. The button next to the box narrows the matches to **Herbs**, **Ore / mining**, **Skinning**, **Vendor-sold**, **Favourites**, **Recent** or **Shopping list** items; with a category chosen, clicking the box lists them without typing.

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
- **Navigate** sets a waypoint to the middle of the selected area (TomTom arrow if available).
- **Clear** removes the marks and the waypoint.

![World map overlay](docs/screenshots/05-worldmap.png)

### 6. Farm with the session HUD

After you press **Navigate** to a drop or gathering area, a session is prepared and the HUD opens. The timer starts by itself when you reach the area. The HUD shows time, farmed items and rate, XP and gold per hour. Use **Pause / Resume**, **Stop** (saves the session and prints a summary) or **Hide**. Show or hide it again with the **Session HUD** button or `/farm hud`.

![Session HUD](docs/screenshots/06-hud.png)

## Slash commands

| Command | What it does |
| --- | --- |
| `/farm`, `/fp`, `/farmplanner` | Open or close the window |
| `/farm <item name or link>` | Open the window on that item, searching the whole world |
| `/farm go <item>` | No window: walk to the most efficient place for the item and prepare a session |
| `/farm list [add\|remove\|clear] <item>` | Show or edit your shopping list |
| `/farm plan` | Find the one zone that covers most of your list and walk you through the stops |
| `/farm route <place>` | Fastest way to a town, flight point or zone (hearthstone, flight paths, boats, riding) and start it |
| `/farm travel` | Open the Travel tab |
| `/farm route debug` | Print what the travel planner sees: bind location, known teleports, node positions |
| `/farm next` / `/farm endtrip` | Go to the next stop of a trip / cancel the trip |
| `/farm fav <item>`, `/farm recent` | Toggle or list favourites, list recent items |
| `/farm tooltip` | Turn the "farm here" line on item tooltips on or off |
| `/farm help` | List the commands |
| `/farm hud` | Show or hide the session HUD |
| `/farm stop` | Stop the current session |
| `/farm history` | Open the session history window (`/farm history chat` prints the last 5 in chat) |
| `/farm clear` | Remove map marks and the waypoint |
| `/farm where` | Print your map id, coordinates and known spawn count (for checking data) |
| `/farm debug` | Print what data FarmPlanner found (useful for bug reports) |

## How the numbers work

- **Spawn positions, levels and drop lists** come from LootInsight's Forever database.
- **Your own kills** (recorded by LootInsight) give the real drop rate once a mob has 5 or more kills.
- **Before that**, the starting estimate comes from the Forever Item Finder database (Classic percentages, shown as `~x% (database)`). Mobs that only appear in a reference list are shown as `unverified` with a very low chance.
- **Vendors, herb and ore nodes, skinning and item names** are generated from the Forever Item Finder data (see below).
- **Mob type and caster/ranged flags** come from what you have targeted or moused over, otherwise they are guessed from the mob name.

Gold counts looted coin plus the vendor sell price of looted items. Fishing is not supported because no data source maps fishing pools to items.

## Updating the bundled data

The files in `Data/` are generated. After Forever Item Finder updates, regenerate them:

```
python tools/build_data.py [path/to/ForeverItemFinder/Data/Items.lua]
```

Review the diff, commit and release. The build of the source data is recorded in each generated file's header.

## Troubleshooting

- **The zone list is empty:** LootInsight is missing or disabled. Run `/farm debug`.
- **No chance numbers for a mob:** you have no kills of it yet, so only the estimate is shown.
- **Something looks wrong on the map:** run `/farm where` on a spot where you know the mob stands and open an issue with the output.
- **Lua errors:** enable `/console scriptErrors 1` and include the message in your report.

## Credits and licence

FarmPlanner is released under the **GNU GPL v3** (see `LICENSE`).

- Vendor, gathering, drop-chance, level and item-name data are derived from [Forever Item Finder](https://www.curseforge.com/wow) (GPL-3.0).
- Spawn and drop lists come from [LootInsight](https://www.curseforge.com/wow), which in turn uses public Wowhead Forever captures.
- Minimap button: LibStub, CallbackHandler, LibDataBroker and LibDBIcon.

Issues and pull requests are welcome.
