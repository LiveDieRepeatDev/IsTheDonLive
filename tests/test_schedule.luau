--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local schedule = require("schedule")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

assertEq(schedule.clampSeconds(nil), 60, "default")
assertEq(schedule.clampSeconds(10), 30, "min")
assertEq(schedule.clampSeconds(999), 300, "max")
assertEq(schedule.clampSeconds(90), 90, "keep")
assertEq(schedule.intervalMs(60), 60000, "ms")

local should, reason = schedule.shouldCheck({
	online = true,
	checking = false,
	force = false,
	becameOnline = false,
	lastSuccessMs = nil,
	nowMs = 1000,
	intervalMs = 60000,
})
assertEq(should, true, "first check")
assertEq(reason, "first check", "first reason")

should = schedule.shouldCheck({
	online = true,
	checking = false,
	force = false,
	becameOnline = false,
	lastSuccessMs = 1000,
	nowMs = 2000,
	intervalMs = 60000,
})
assertEq(should, false, "waiting")

should = schedule.shouldCheck({
	online = true,
	checking = false,
	force = false,
	becameOnline = false,
	lastSuccessMs = 1000,
	nowMs = 62000,
	intervalMs = 60000,
})
assertEq(should, true, "interval elapsed")

print("test_schedule ok")
