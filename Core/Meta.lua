local ADDON, FP = ...

-- The name players see. Change it here and everything that shows it follows (chat messages, window title,
-- tooltips, the minimap button). The folder, .toc file and saved variable keep their old name on purpose:
-- renaming those would break existing installs and lose saved data.
FP.NAME = "FARM & TRAVEL ADVISOR"

-- Start of every chat message the addon prints.
FP.PREFIX = "|cff33ff99" .. FP.NAME .. ":|r "

-- The version shown in the window header. The .toc version is filled in by the packager, so this is the one to
-- change by hand with each release (and add the matching section to CHANGELOG.md).
FP.VERSION = "4.0.0"
