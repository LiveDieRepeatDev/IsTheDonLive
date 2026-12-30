--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local youtube = require("youtube")
local platforms = require("platforms")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local liveHtml = table.concat({
	"youtube TheBlackDon UCrQTCWlRKkDPFW9eympklkQ",
	'<link rel="canonical" href="https://www.youtube.com/watch?v=ypbyOUB1caA">',
	'<meta property="og:title" content="Power is back on! Day 2 Learning M&amp;K">',
	'"isLive":true',
	'"isLiveNow":true',
	'"originalViewCount":"6"',
	'"category":"Science \\u0026 Technology"',
}, "\n")

local live, liveErr = youtube.fromHtml(liveHtml)
assertEq(liveErr, nil, "live parse err")
assertEq(live.live, true, "live flag")
assertEq(live.videoId, "ypbyOUB1caA", "video id")
assertEq(live.watchUrl, "https://www.youtube.com/watch?v=ypbyOUB1caA", "watch url")
assertEq(live.title, "Power is back on! Day 2 Learning M&K", "title unescape")
assertEq(live.game, "Science & Technology", "category unescape")
assertEq(live.viewers, 6, "viewers")
assertEq(platforms.clickUrl("youtube", live), "https://www.youtube.com/watch?v=ypbyOUB1caA", "live click url")

local offlineHtml = table.concat({
	"youtube TheBlackDon",
	'<link rel="canonical" href="https://www.youtube.com/channel/UCrQTCWlRKkDPFW9eympklkQ">',
	'<meta property="og:title" content="TheBlackDon">',
}, "\n")
local offline = youtube.fromHtml(offlineHtml)
assertEq(offline.live, false, "offline flag")
assertEq(offline.watchUrl, "https://www.youtube.com/@TheBlackDon/live", "offline watch url")
assertEq(platforms.clickUrl("youtube", offline), "https://www.youtube.com/@TheBlackDon/live", "offline click url")

local padded = string.rep("x", 200000) .. liveHtml
local paddedLive = youtube.fromHtml(padded)
assertEq(paddedLive.live, true, "padded live")
assertEq(paddedLive.videoId, "ypbyOUB1caA", "padded video id")

print("test_youtube ok")
