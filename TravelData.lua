local _, FP = ...

-- Hand-maintained travel data (coordinates in percent of the zone map, approximate). Zone names must match
-- the client's zone names; nodes whose zone is unknown to the client are skipped. Flight points you have
-- opened in game are learned exactly (see Travel.lua) and replace the approximate ones of that continent.
-- nodes: kind|faction (A, H or N for both)|zone|name|x|y     kind: fp (flight point), dock, hub
-- links: kind|from|to|seconds (average wait included)|faction
FP.TravelData = {
  nodes = [=[
fp|A|Stormwind City|Stormwind|66.3|62.1
fp|A|Ironforge|Ironforge|55.7|47.8
fp|A|Dun Morogh|Kharanos|45.6|51.4
fp|A|Westfall|Sentinel Hill|56.5|52.6
fp|A|Redridge Mountains|Lakeshire|30.6|59.4
fp|A|Duskwood|Darkshire|77.5|44.3
fp|A|Loch Modan|Thelsamar|33.9|50.9
fp|A|Wetlands|Menethil Harbor|9.5|59.7
fp|A|Hillsbrad Foothills|Southshore|49.4|52.4
fp|A|Arathi Highlands|Refuge Pointe|45.8|46.1
fp|A|The Hinterlands|Aerie Peak|11.1|46.0
fp|A|Western Plaguelands|Chillwind Camp|43.1|84.3
fp|A|Burning Steppes|Morgan's Vigil|84.2|68.3
fp|A|Blasted Lands|Nethergarde Keep|66.2|19.4
fp|N|Eastern Plaguelands|Light's Hope Chapel|81.5|59.3
fp|N|Searing Gorge|Thorium Point|37.9|30.8
fp|N|Stranglethorn Vale|Booty Bay|27.5|77.8
fp|H|Stranglethorn Vale|Grom'gol Base Camp|32.5|29.3
fp|H|Badlands|Kargath|3.4|47.7
fp|H|Swamp of Sorrows|Stonard|45.5|57.0
fp|H|Silverpine Forest|The Sepulcher|45.5|42.5
fp|H|Undercity|Undercity|63.3|48.6
fp|H|Hillsbrad Foothills|Tarren Mill|60.3|18.5
fp|H|Arathi Highlands|Hammerfall|73.1|32.7
fp|H|The Hinterlands|Revantusk Village|77.7|81.2
fp|H|Burning Steppes|Flame Crest|65.7|24.2
hub|A|Darnassus|Darnassus|36.6|50.0
fp|A|Teldrassil|Rut'theran Village|58.4|94.0
fp|A|Darkshore|Auberdine|36.3|45.6
fp|A|Ashenvale|Astranaar|34.4|48.0
fp|A|Stonetalon Mountains|Stonetalon Peak|36.4|7.2
fp|A|Desolace|Nijel's Point|64.8|10.0
fp|A|Feralas|Feathermoon Stronghold|30.2|43.2
fp|A|Thousand Needles|Thalanaar|89.5|45.9
fp|A|Dustwallow Marsh|Theramore Isle|67.5|51.3
fp|A|Felwood|Talonbranch Glade|62.5|24.1
fp|A|Azshara|Talrendis Point|11.9|77.6
fp|N|Tanaris|Gadgetzan|51.0|29.3
fp|N|Un'Goro Crater|Marshal's Refuge|45.2|5.8
fp|N|Silithus|Cenarion Hold|49.9|36.5
fp|N|Winterspring|Everlook|62.3|36.6
fp|N|Felwood|Emerald Sanctuary|51.5|82.2
fp|N|Moonglade|Moonglade|48.1|67.5
fp|N|The Barrens|Ratchet|63.1|37.2
fp|H|Orgrimmar|Orgrimmar|45.1|63.9
fp|H|Durotar|Razor Hill|52.3|41.9
fp|H|Thunder Bluff|Thunder Bluff|47.0|49.8
fp|H|Mulgore|Bloodhoof Village|47.7|61.6
fp|H|The Barrens|The Crossroads|51.5|30.3
fp|H|The Barrens|Camp Taurajo|44.5|59.2
fp|H|Stonetalon Mountains|Sun Rock Retreat|45.1|59.8
fp|H|Ashenvale|Splintertree Post|73.2|61.1
fp|H|Ashenvale|Zoram'gar Outpost|12.2|33.8
fp|H|Desolace|Shadowprey Village|21.6|74.1
fp|H|Thousand Needles|Freewind Post|45.1|49.1
fp|H|Feralas|Camp Mojache|75.4|44.3
fp|H|Dustwallow Marsh|Brackenwall Village|36.2|30.8
fp|H|Felwood|Bloodvenom Post|34.5|53.3
fp|H|Azshara|Valormok|22.0|49.2
dock|A|Wetlands|Menethil Harbor docks|4.9|57.2
dock|A|Darkshore|Auberdine docks|33.0|40.5
dock|A|Teldrassil|Rut'theran docks|56.6|92.4
dock|A|Dustwallow Marsh|Theramore docks|71.4|56.2
dock|N|The Barrens|Ratchet docks|63.9|38.4
dock|N|Stranglethorn Vale|Booty Bay docks|25.5|73.0
dock|H|Durotar|Orgrimmar zeppelin tower|50.9|13.9
dock|H|Tirisfal Glades|Undercity zeppelin tower|60.7|58.7
dock|H|Stranglethorn Vale|Grom'gol zeppelin tower|31.2|29.5
dock|A|Stormwind City|Deeprun Tram (Stormwind)|66.0|9.0
dock|A|Ironforge|Deeprun Tram (Ironforge)|76.5|51.2
]=],
  links = [=[
boat|Menethil Harbor docks|Auberdine docks|330|A
boat|Menethil Harbor docks|Theramore docks|330|A
boat|Auberdine docks|Rut'theran docks|270|A
boat|Ratchet docks|Booty Bay docks|330|N
zeppelin|Orgrimmar zeppelin tower|Undercity zeppelin tower|330|H
zeppelin|Orgrimmar zeppelin tower|Grom'gol zeppelin tower|330|H
zeppelin|Undercity zeppelin tower|Grom'gol zeppelin tower|330|H
tram|Deeprun Tram (Stormwind)|Deeprun Tram (Ironforge)|150|A
walk|Darnassus|Rut'theran Village|90|A
]=],
  -- spell id|key|label|destination node (or @hearth)|seconds|faction
  teleports = [=[
3561|tp_stormwind|Teleport: Stormwind|Stormwind|12|A
3562|tp_ironforge|Teleport: Ironforge|Ironforge|12|A
3565|tp_darnassus|Teleport: Darnassus|Darnassus|12|A
3567|tp_orgrimmar|Teleport: Orgrimmar|Orgrimmar|12|H
3563|tp_undercity|Teleport: Undercity|Undercity|12|H
3566|tp_thunderbluff|Teleport: Thunder Bluff|Thunder Bluff|12|H
18960|tp_moonglade|Teleport: Moonglade (druid)|Moonglade|12|N
556|astral|Astral Recall (shaman)|@hearth|12|N
]=],
}
