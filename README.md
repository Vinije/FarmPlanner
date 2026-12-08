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
- **Farming session HUD**: the timer starts automatically when you arrive in the area. It tracks time, XP and XP/hour, farmed items, items per hour, and gold (looted coin plus vendor value of items) with gold per hour. Sessions are saved to a history.
- **Suggestions**: written advice about the mob levels in an area and the best drop spot overall.
- **Honest numbers**: drop chances come from your own kills, with a database estimate as a starting point. Anything unverified is clearly marked.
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

Open the window with `/farm`, `/fp` or the minimap button. Pick a zone in the left list, or choose **\* Anywhere (all zones)** at the top to search the whole world. The zone map appears as the window background.

![Choosing a zone](docs/screenshots/01-zone.png)

### 2. Choose the item

Type in the search box to find the item or reagent. The button next to it narrows the list to **Herbs**, **Ore / mining**, **Skinning** or **Vendor-sold** items.

![Choosing an item](docs/screenshots/02-item.png)

### 3. Read the results

The middle column shows the zone map with every result on it and a list of results below it:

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
| `/farm hud` | Show or hide the session HUD |
| `/farm stop` | Stop the current session |
| `/farm history` | Print your last 5 sessions |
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
