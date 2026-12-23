-- Minimal assertion and test runner library.
local passedCount, failedCount = 0, 0

function test(name, fn)
  local success, err = xpcall(fn, function(e)
    return tostring(e) .. "\n" .. debug.traceback("", 3)
  end)
  if success then
    passedCount = passedCount + 1
    print("  ok    " .. name)
  else
    failedCount = failedCount + 1
    print("  FAIL  " .. name .. "\n        " .. tostring(err):gsub("\n", "\n        "))
  end
end

function eq(actual, expected, message)
  if actual ~= expected then
    error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function ok(value, message)
  if not value then
    error(message or "expected a true value", 2)
  end
end

function near(actual, expected, tolerance, message)
  if math.abs(actual - expected) > (tolerance or 1e-6) then
    error((message or "numbers differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function contains(text, substring, message)
  if not tostring(text):find(substring, 1, true) then
    error((message or "text does not contain") .. ": '" .. substring .. "' not in '" .. tostring(text):sub(1, 200) .. "'", 2)
  end
end

function test_summary()
  return passedCount, failedCount
end
