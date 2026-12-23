local ADDON_NAME, FP = ...

-- Display name used across chat output, window titles, tooltips, and the minimap button.
-- Folder name, .toc file, and SavedVariables name stay "FarmPlanner" to preserve existing installs.
FP.ADDON_NAME = ADDON_NAME
FP.NAME = "FARM & TRAVEL ADVISOR"
FP.PREFIX = "|cff33ff99" .. FP.NAME .. ":|r "

-- Shown in the window header. Update manually alongside CHANGELOG.md on each release.
FP.VERSION = "4.0.0"
