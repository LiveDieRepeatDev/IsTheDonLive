--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local kick = require("kick")
local platforms = require("platforms")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local live, liveErr = kick.fromApi({
	slug = "theblackdon",
	user = { username = "TheBlackDon" },
	livestream = {
		is_live = true,
		session_title = "hello kick",
		viewer_count = 8,
		categories = { { name = "Just Chatting" } },
	},
})
assertEq(liveErr, nil, "live parse err")
assertEq(live.ok, true, "live ok")
assertEq(live.live, true, "live flag")
assertEq(live.title, "hello kick", "live title")
assertEq(live.game, "Just Chatting", "live game")
assertEq(live.viewers, 8, "live viewers")
assertEq(live.watchUrl, "https://kick.com/theblackdon", "live watch url")
assertEq(platforms.clickUrl("kick", live), "https://kick.com/theblackdon", "live click url")

local offline = kick.fromApi({
	slug = "theblackdon",
	user = { username = "TheBlackDon" },
	livestream = nil,
})
assertEq(offline.live, false, "offline flag")
assertEq(offline.title, nil, "offline title")

local htmlLive = kick.fromHtml('kick theblackdon {"is_live":true,"session_title":"page live","viewer_count":4}')
assertEq(htmlLive.live, true, "html live")
assertEq(htmlLive.title, "page live", "html title")
assertEq(htmlLive.viewers, 4, "html viewers")

local escapedLive = kick.fromHtml('kick theblackdon {\\"session_title\\":\\"escaped live\\",\\"is_live\\":true,\\"viewer_count\\":9}')
assertEq(escapedLive.live, true, "escaped html live")
assertEq(escapedLive.title, "escaped live", "escaped html title")
assertEq(escapedLive.viewers, 9, "escaped html viewers")

local htmlOffline = kick.fromHtml("kick theblackdon channel page")
assertEq(htmlOffline.live, false, "html offline")

print("test_kick ok")
