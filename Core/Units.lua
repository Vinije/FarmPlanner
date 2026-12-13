local ADDON, FP = ...

-- Distance units: the game measures in yards; players can switch the display to meters in Settings > General.
-- Every distance shown to the player goes through here.
local U = {}
FP.Units = U

local METERS_PER_YARD = 0.9144

function U.IsMetric()
  return FP.DB.Get().metric == true
end

function U.SetMetric(on)
  FP.DB.Get().metric = on and true or nil
end

-- "320 yd" / "292 m", and "1.2 km" for long distances in either unit.
function U.Distance(yards)
  local m = U.IsMetric()
  local v = m and yards * METERS_PER_YARD or yards
  if v >= 1000 then return string.format("%.1f km", v / 1000) end
  return string.format("%.0f %s", v, m and "m" or "yd")
end

-- A speed in yards per second, e.g. "7 yd/s" or "6 m/s".
function U.Speed(yardsPerSecond)
  if U.IsMetric() then return string.format("%.0f m/s", yardsPerSecond * METERS_PER_YARD) end
  return string.format("%.0f yd/s", yardsPerSecond)
end
