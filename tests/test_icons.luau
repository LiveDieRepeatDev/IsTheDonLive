--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local icons = require("icons")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local path, kind = icons.pick(true, {
	live = "/tmp/icon-live.png",
	offline = "/tmp/icon-offline.png",
	avatar = "/tmp/avatar.png",
})
assertEq(path, "/tmp/icon-live.png", "live path")
assertEq(kind, "live", "live kind")

path, kind = icons.pick(false, {
	live = "/tmp/icon-live.png",
	offline = "/tmp/icon-offline.png",
	avatar = "/tmp/avatar.png",
})
assertEq(path, "/tmp/icon-offline.png", "offline path")
assertEq(kind, "offline", "offline kind")

path, kind = icons.pick(true, {
	offline = "/tmp/icon-offline.png",
	avatar = "/tmp/avatar.png",
})
assertEq(path, "/tmp/icon-offline.png", "live missing falls back")
assertEq(kind, "offline", "fallback kind")

path, kind = icons.pick(false, {})
assertEq(path, nil, "missing path")
assertEq(kind, "missing", "missing kind")

print("test_icons ok")
