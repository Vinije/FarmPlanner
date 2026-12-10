-- A very small test library: test(name, fn), eq / ok / near / contains, and a summary at the end.
local passed, failed = 0, 0

function test(name, fn)
  local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 3) end)
  if ok then
    passed = passed + 1
    print("  ok    " .. name)
  else
    failed = failed + 1
    print("  FAIL  " .. name .. "\n        " .. tostring(err):gsub("\n", "\n        "))
  end
end

function eq(a, b, msg)
  if a ~= b then error((msg or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

function ok(v, msg)
  if not v then error(msg or "expected a true value", 2) end
end

function near(a, b, tol, msg)
  if math.abs(a - b) > (tol or 1e-6) then error((msg or "numbers differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

function contains(text, part, msg)
  if not tostring(text):find(part, 1, true) then
    error((msg or "text does not contain") .. ": '" .. part .. "' not in '" .. tostring(text):sub(1, 200) .. "'", 2)
  end
end

function test_summary()
  return passed, failed
end
