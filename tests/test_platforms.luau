--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local platforms = require("platforms")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

assertEq(platforms.normalize(nil), "twitch", "default")
assertEq(platforms.normalize("YouTube"), "youtube", "case")
assertEq(platforms.normalize("kick"), "kick", "kick")
assertEq(platforms.normalize("mixer"), "twitch", "unknown")
assertEq(platforms.channelUrl("twitch"), "https://www.twitch.tv/theblack_don", "twitch url")
assertEq(platforms.channelUrl("kick"), "https://kick.com/theblackdon", "kick url")
assertEq(platforms.channelUrl("youtube"), "https://www.youtube.com/@TheBlackDon/live", "youtube url")
assertEq(platforms.clickUrl("twitch", { live = true }), "https://www.twitch.tv/theblack_don", "twitch click")
assertEq(platforms.label("youtube"), "YouTube", "label")

print("test_platforms ok")
