# Farm & Travel Advisor (`FarmPlanner`) — Developer Guide

> **Version:** `4.0.0` | **Client:** WoW Forever (`1.60.1`, Interface `16001`) | **License:** GPL-3.0  
> **Folder / TOC / SavedVariables:** Kept as `FarmPlanner` / `FarmPlannerDB` so existing installs and saved data are preserved across updates.

---

## 1. Architecture & Directory Overview

The addon is organized into strict, single-responsibility layers loaded in order by `FarmPlanner.toc`:

| Layer | Folder | Responsibility |
| :--- | :--- | :--- |
| **Bootstrap & Core** | `Core/` | Client API compatibility shims (`Compat.lua`), SavedVariables & migrations (`DB.lua`), cooperative coroutine scheduler (`Jobs.lua`), addon metadata (`Meta.lua`), unit formatting (`Units.lua`), loading spinner (`Spinner.lua`), and slash commands / event wiring (`Main.lua`). |
| **Static Data** | `Data/` | Pre-baked, read-only Lua tables generated offline by `tools/build_data.py` (`DropData.lua`, `SpawnData.lua`, `GatherData.lua`, `VendorData.lua`, `ItemNames.lua`, `MarketData.lua`, `MobLevels.lua`, `NpcData.lua`, `RecipeData.lua`, `DungeonData.lua`, `Evidence.lua`). |
| **World Query Layer** | `World/` | Decodes and queries `Data/` (`Data.lua`, `Vendors.lua`, `Gather.lua`, `Export.lua`). Handles base-64 spawn decoding, drop-rate blending, mob traits/filtering, merchant stock recording, and optional `LootInsight` integration. |
| **Travel Engine** | `Travel/` | Hand-maintained node/link graph (`TravelData.lua`) + Dijkstra shortest-path router (`Travel.lua`) combining riding, flight paths (including learned nodes), boats, zeppelins, tram, hearthstone, and teleport spells. |
| **Farm & Session Logic** | `Farm/` | Spatial grid clustering & spot scoring (`Planner.lua`), multi-stop farm lists / pricing / crafting hooks / slash commands (`Plan.lua`), live session tracking & pit-stop HUD (`Session.lua`), and automatic multi-stop progression (`Follow.lua`). |
| **Map & Navigation** | `Map/` | World map art & explored tile renderer (`MapArt.lua`), world map overlays with marching-squares contours & Chaikin smoothing (`Map.lua`), minimap route lines (`RouteView.lua`), real-terrain loop refinement (`WalkLoops.lua`), and navigation provider abstraction (`Nav.lua`). |
| **User Interface** | `UI/` | Shared state (`State.lua`), color/texture/font tokens (`Theme.lua`), coordinates (`Layout.lua`), reusable widgets (`Widgets.lua`), text formatters (`Format.lua`), detail text builders (`Details.lua`), header/sections (`Sections.lua`), search dropdowns (`Search.lua`), filter pop-ups (`Filters.lua`), mode tabs (`Modes.lua`), 3D mob preview cards (`Mobs.lua`), map preview (`Preview.lua`), farm list editor (`Lists.lua`), results pane (`Results.lua`), settings page (`Settings.lua`), session history (`History.lua`), and main window shell (`Window.lua`). |
| **Offline Tests** | `tests/` | Headless Lua 5.1 unit test suite run via `python tests/run.py` using `lupa`, WoW API stubs (`stubs.lua`), and a fake world (`fixtures.lua`). |
| **Build & Data Tools** | `tools/` | Offline Python scripts to rebuild `Data/*.lua` (`build_data.py`), merge kill evidence (`import_evidence.py`), and convert raw art in `tools/art/` into runtime `.tga` icons (`build_icons.py`). |

### Load Order (`FarmPlanner.toc`)
1. `embeds.xml` (`LibStub`, `CallbackHandler-1.0`, `LibDataBroker-1.1`, `LibDBIcon-1.0`)
2. `Core\` — `Meta`, `Compat`, `DB`, `Jobs`, `Units`, `Spinner`
3. `Data\` — Static tables (must load before `World/`)
4. `World\` — `Data`, `Vendors`, `Gather`, `Export`
5. `Travel\` — `TravelData`, `Travel`
6. `Farm\` — `Planner`, `Plan`, `Session`, `Follow`
7. `Map\` — `MapArt`, `Map`, `RouteView`, `WalkLoops`, `Nav`
8. `UI\` — `Theme`, `Layout`, `State`, `Widgets`, `Format`, `Details`, `Mobs`, `Sections`, `Search`, `Filters`, `Modes`, `Preview`, `Lists`, `Results`, `Settings`, `History`, `Window`
9. `Core\Main.lua` — Registers slash commands (`/farm`, `/farmplanner`, `/fp`), login warm-up job, unit watcher, and minimap launcher.

> **Important Cross-File Rule:** Every file receives the same addon namespace via `local ADDON_NAME, FP = ...`. Modules attach their public tables to `FP` (e.g., `FP.DB`, `FP.Planner`, `FP.UI`) and look up sibling modules at **call time** rather than load time whenever load order could matter.

---

## 2. How Lua Works with the WoW API

If you are coming from standard Lua or another language, keep these WoW-specific runtime rules in mind:

### A. Lua 5.1 Sandbox
WoW runs a **modified Lua 5.1** environment. There is no filesystem access (`io`), no OS shell (`os.execute`), and no `require()`. All addon files are listed in `FarmPlanner.toc` and executed sequentially by the client at login/reload.
- **Shared Addon Table:** The client passes `(addonName, addonTable)` into every file's vararg (`...`), so `local _, FP = ...` gives all files a private shared table without polluting `_G`.
- **SavedVariables:** Only globals declared in `## SavedVariables: FarmPlannerDB` inside `FarmPlanner.toc` are persisted to disk when the player logs out or runs `/reload`. Always read and mutate it through `FP.DB.Get()` or `FP.DB.Section(name, defaults)`.

### B. Event-Driven Architecture
WoW UI code never runs an infinite loop. Instead, addons create lightweight `Frame` objects and subscribe to game events:
```lua
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    FP.DB.Get()
    self:UnregisterEvent("ADDON_LOADED")
  end
end)
```
Key events used in **FarmPlanner**:
- `ADDON_LOADED` (`Core/Main.lua`, `Farm/Plan.lua`) — Initializes `FarmPlannerDB`, warms data caches, registers the minimap button, and hooks crafting windows.
- `PLAYER_LOGIN` (`Farm/Plan.lua`) — Hooks item tooltips and crafting frames.
- `PLAYER_TARGET_CHANGED` / `UPDATE_MOUSEOVER_UNIT` (`Core/Main.lua`) — Records creature level, type, classification, and mana presence into `db.npc`.
- `TAXIMAP_OPENED` (`Travel/Travel.lua`) — Learns exact flight point coordinates on the player's continent.
- `MERCHANT_SHOW` / `MERCHANT_UPDATE` / `MERCHANT_CLOSED` (`World/Vendors.lua`, `Farm/Session.lua`, `Farm/Follow.lua`) — Records real vendor stock/limited counts and advances pit-stop or farm-list follow logic.
- `CHAT_MSG_LOOT`, `CHAT_MSG_MONEY`, `PLAYER_XP_UPDATE`, `QUEST_TURNED_IN`, `BAG_UPDATE_DELAYED`, `UPDATE_INVENTORY_DURABILITY` (`Farm/Session.lua`) — Tracks live session stats, XP (excluding quest turn-ins by default), pit-stop triggers, and bag-change progress.
- `USER_WAYPOINT_UPDATED` (`Map/Nav.lua`) — Auto-routes to player-placed map pins when enabled.
- `TRADE_SKILL_SHOW`, `CRAFT_SHOW`, `TRADE_SKILL_DATA_SOURCE_CHANGED` (`Farm/Plan.lua`) — Attaches **Farm Mats** and **New list** buttons to profession windows.

### C. Coroutines & Frame Budgets (`Core/Jobs.lua`)
Scanning hundreds of zones or thousands of spawn points in a single frame causes visible stutters. `FP.Jobs` wraps heavy loops in Lua coroutines driven by an `OnUpdate` handler with a **4 ms frame budget** (`FRAME_BUDGET_MS = 4`):
- Call `FP.Jobs.Yield()` inside long loops.
- When called outside a job (e.g., synchronous tests), `Yield()` is a safe no-op.
- Running jobs expose `Jobs.Count()` and `Jobs.Label()`, which drive the animated spinner in `UI/Window.lua`.

### D. Defensive API Calls (`pcall`, Secret Values, and Client Shims)
WoW client APIs differ between Classic/Forever/Retail builds, and certain values in combat or instances can be **secret values** (`issecretvalue(v)`). Always:
1. Route common client calls through **`Core/Compat.lua`** (`Compat.After`, `Compat.GetFaction`, `Compat.GetPlayerLevel`, `Compat.GetBindLocation`, `Compat.GetItemCount`, `Compat.GetItemCooldownLeft`, `Compat.IsSpellKnown`).
2. Guard optional or version-sensitive APIs with `pcall(...)` (e.g., `C_Map.GetMapArtLayers`, `C_Item.GetItemInfo`, `ShortestPathForever.API.Navigate`).
3. Check `issecretvalue(val)` before doing arithmetic or string matching on unit GUIDs, coordinates, loot messages, or XP values.

---

## 3. APIs Used by FarmPlanner

### Built-In WoW Client APIs
| Domain | APIs Used | Where |
| :--- | :--- | :--- |
| **Maps & Coordinates** | `C_Map.GetBestMapForUnit`, `C_Map.GetPlayerMapPosition`, `C_Map.GetWorldPosFromMapPos`, `C_Map.GetMapInfo`, `C_Map.GetMapArtLayers`, `C_Map.GetMapArtLayerTextures`, `C_MapExplorationInfo.GetExploredMapTextures`, `C_Map.GetUserWaypoint`, `C_Map.SetUserWaypoint`, `C_Map.ClearUserWaypoint`, `C_SuperTrack.SetSuperTrackedUserWaypoint`, `UiMapPoint.CreateFromCoordinates`, `CreateVector2D` | `World/Vendors.lua`, `World/Data.lua`, `Map/MapArt.lua`, `Map/Map.lua`, `Map/Nav.lua` |
| **Items, Bags & Containers** | `C_Item.GetItemCount` / `GetItemCount`, `C_Item.GetItemInfo`, `C_Item.GetItemIconByID`, `C_Item.GetItemQualityColor`, `C_Item.RequestLoadItemDataByID`, `C_Container.GetItemCooldown` / `GetItemCooldown`, `C_Container.GetContainerNumFreeSlots` / `GetContainerNumFreeSlots` | `Core/Compat.lua`, `World/Data.lua`, `Farm/Plan.lua`, `Farm/Session.lua` |
| **Units & Player** | `UnitLevel`, `UnitFactionGroup`, `UnitXP`, `UnitXPMax`, `UnitGUID`, `UnitExists`, `UnitIsPlayer`, `UnitCreatureType`, `UnitClassification`, `UnitPowerMax`, `GetUnitSpeed`, `IsMounted`, `IsIndoors`, `GetPlayerFacing`, `GetBindLocation`, `GetInventoryItemDurability` | `Core/Compat.lua`, `World/Data.lua`, `Travel/Travel.lua`, `Farm/Session.lua`, `Map/RouteView.lua` |
| **Professions & Merchants** | `C_TradeSkillUI.GetRecipeSchematic`, `C_TradeSkillUI.GetRecipeInfo`, `GetTradeSkill*`, `GetCraft*`, `GetMerchantNumItems`, `GetMerchantItemLink`, `GetMerchantItemInfo` | `Farm/Plan.lua`, `World/Vendors.lua` |
| **Travel & Spells** | `C_TaxiMap.GetAllTaxiNodes`, `GetTaxiMapID`, `C_SpellBook.IsSpellKnown` / `IsSpellKnown` | `Travel/Travel.lua`, `Core/Compat.lua` |
| **UI, Models & Tooltips** | `CreateFrame`, `PlayerModel` / `Model` (`SetCreature`, `SetDisplayInfo`, `GetDisplayInfo`, `SetAnimation`), `TooltipDataProcessor.AddTooltipPostCall` / `GameTooltip:HookScript`, `StaticPopupDialogs`, `C_Timer.After`, `C_Timer.NewTicker`, `C_CVar.GetCVar` / `GetCVar` | `UI/*.lua`, `Farm/Plan.lua`, `Farm/Session.lua`, `Core/Compat.lua` |

### Optional External Addon Integrations
All external addons are **100% optional** and wrapped in existence checks + `pcall`:
- **Shortest Path Forever** (`_G.ShortestPathForever.API`, v1/v2) — Primary navigation provider, real-terrain walk costs (`EstimateWalks`, `WalkPath`), and failure fallback (`JourneyState`).
- **TomTom** (`_G.TomTom.AddWaypoint` / `RemoveWaypoint`) — Secondary waypoint provider.
- **Auctionator** (`_G.Auctionator.API.v1.GetAuctionPriceByItemID`) — Live AH prices for *Farm or Buy?* math and craft cost estimates.
- **TradeSkillMaster (TSM)** (`_G.TSM_API.GetCustomPriceValue`) — Fallback live AH price source (`DBMarket`).
- **LootInsight** (`_G.LootTooltipRetailUI`, `LootTooltipRetailNpcKills`, `LootTooltipRetailObservedLoot`, etc.) — Optional extra drop evidence and world DB seed.
- **Leatrix Maps** — Optional runtime texture lookup for dungeon boss floor art (never bundled inside FarmPlanner's zip).
- **Embedded Libraries (`Libs/`)** — `LibStub`, `CallbackHandler-1.0`, `LibDataBroker-1.1`, `LibDBIcon-1.0` (minimap button).

---

## 4. Common Maintenance Workflows

### Running the Unit Test Suite
Always run the offline tests before committing or cutting a release:
```bash
pip install lupa
python tests/run.py
# Or run a single suite:
python tests/run.py planner
```
The test runner loads the addon in exact `FarmPlanner.toc` order inside a fresh Lua 5.1 runtime for each `tests/test_*.lua` file.

### Updating SavedVariables Schema (`Core/DB.lua`)
1. Increment `SCHEMA_VERSION` in `Core/DB.lua`.
2. Add a new `[N] = function(db) ... end` migration entry in `MIGRATIONS` that safely converts old profiles without losing user data.
3. Add a migration test in `tests/test_db.lua`.

### Adding a New Slash Command
1. Add a handler entry to `SLASH_HANDLERS` in `Core/Main.lua` (for simple commands), **or** add a branch in `FP.Plan.Slash` (for item/list commands with arguments).
2. Update `handleHelpCommand()` in `Core/Main.lua`.

### Rebuilding Data & Icons (`tools/`)
- **Rebuild bundled Lua data:** Run `python tools/build_data.py` after updating source captures.
- **Merge local kill evidence:** Run `/farm export` in-game, `/reload`, then run `python tools/import_evidence.py`.
- **Rebuild UI icons:** Place high-res source art in `tools/art/`, run `python tools/build_icons.py`, and reference the exported `.tga` in `UI/Theme.lua` (`FP.Theme.TEX`).

### Release Hygiene (`.pkgmeta`)
Make sure `.pkgmeta` excludes `tools/`, `tests/`, `docs/`, and `.git/` so CurseForge users only download the lightweight runtime addon (raw source art in `tools/art/` exceeds 19 MB).
Before tagging a release:
1. Bump `FP.VERSION` in `Core/Meta.lua`.
2. Add the matching version entry to `CHANGELOG.md`.
3. Run `python tests/run.py` and verify all 5 test files pass.
4. Smoke-test in-game: `/farm`, `/farm debug`, `/farm nav`, `/farm map`, and opening a profession window.