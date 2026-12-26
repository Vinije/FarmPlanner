local _, FP = ...

-- Distance unit conversion and formatting.
-- WoW coordinates/distances are in yards; users may toggle metric display in Settings.
local Units = {}
FP.Units = Units

local METERS_PER_YARD = 0.9144

function Units.IsMetric()
  return FP.DB.Get().metric == true
end

function Units.SetMetric(enabled)
  FP.DB.Get().metric = enabled and true or nil
end

-- Formats a distance in yards as "320 yd" / "292 m", or "1.2 km" for long distances.
function Units.Distance(yards)
  local useMetric = Units.IsMetric()
  local value = useMetric and (yards * METERS_PER_YARD) or yards
  if value >= 1000 then
    return string.format("%.1f km", value / 1000)
  end
  return string.format("%.0f %s", value, useMetric and "m" or "yd")
end
