--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local twitch = require("twitch")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local live, liveErr = twitch.fromGql({
	data = {
		user = {
			login = "theblack_don",
			displayName = "theblack_don",
			profileImageURL = "https://example.test/avatar.png",
			stream = {
				id = "1",
				title = "hello",
				type = "live",
				viewersCount = 12,
				game = { name = "Just Chatting" },
			},
		},
	},
})
assertEq(liveErr, nil, "live parse err")
assertEq(live.ok, true, "live ok")
assertEq(live.live, true, "live flag")
assertEq(live.title, "hello", "live title")
assertEq(live.game, "Just Chatting", "live game")
assertEq(live.viewers, 12, "live viewers")
assertEq(twitch.iconKind(live.live), "live", "live icon")
assertEq(twitch.clickUrl(true), "https://www.twitch.tv/theblack_don", "live click url")
assertEq(twitch.clickOpensStream(true), true, "live click opens stream")

local offline = twitch.fromGql({
	data = {
		user = {
			login = "theblack_don",
			displayName = "theblack_don",
			profileImageURL = "https://example.test/avatar.png",
			stream = nil,
		},
	},
})
assertEq(offline.live, false, "offline flag")
assertEq(twitch.iconKind(offline.live), "offline", "offline icon")
assertEq(twitch.clickUrl(false), "https://www.twitch.tv/theblack_don", "offline click url")
assertEq(twitch.clickOpensStream(false), false, "offline click opens channel")

local missing, missingErr = twitch.fromGql({ data = { user = nil } })
assertEq(missing, nil, "missing user")
assertEq(missingErr ~= nil, true, "missing user err")

local htmlLive = twitch.fromHtml('<meta property="og:image" content="https://cdn.example/p.png"><script>{"isLiveBroadcast":true}</script> twitch')
assertEq(htmlLive.live, true, "html live")
assertEq(htmlLive.profileImageURL, "https://cdn.example/p.png", "html avatar")

local htmlOffline = twitch.fromHtml('<meta property="og:image" content="https://cdn.example/p.png"> twitch channel')
assertEq(htmlOffline.live, false, "html offline")

print("test_twitch ok")
