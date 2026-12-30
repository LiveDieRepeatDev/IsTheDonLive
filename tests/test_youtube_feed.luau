--!nonstrict

package.path = "../theblack-don-live/lib/?.luau;" .. package.path
local feed = require("youtube_feed")

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
	end
end

local function card(videoId, title, badge)
	local badgeJson = ""
	if badge ~= nil then
		badgeJson = '"thumbnailBadgeViewModel":{"text":"' .. badge .. '","badgeStyle":"THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"},'
	end
	return table.concat({
		'"lockupViewModel":{',
		'"contentImage":{"thumbnailViewModel":{"image":{"sources":[{"url":"https://i.ytimg.com/vi/' .. videoId .. '/hq720.jpg"}]}}},',
		badgeJson,
		'"metadata":{"lockupMetadataViewModel":{"title":{"content":"' .. title .. '"}}}',
		"}",
	})
end

local html = table.concat({
	"youtube TheBlackDon UCrQTCWlRKkDPFW9eympklkQ",
	card("ypbyOUB1caA", "Current live stream", "LIVE"),
	card("IDxDpZn2-OQ", "My AI Workflow On Linux w/ Opencode \\u0026 Herdr"),
}, "\n")

-- Past streams are excluded by reading the videos tab, which does not list them.
-- A LIVE badge on a card is skipped even if it appears.
local latest, err = feed.fromVideosHtml(html)
assertEq(err, nil, "parse err")
assertEq(latest.videoId, "IDxDpZn2-OQ", "skips live card")
assertEq(latest.title, "My AI Workflow On Linux w/ Opencode & Herdr", "title unescape")
assertEq(latest.watchUrl, "https://www.youtube.com/watch?v=IDxDpZn2-OQ", "watch url")
assertEq(latest.thumbnailUrl, "https://i.ytimg.com/vi/IDxDpZn2-OQ/hqdefault.jpg", "thumbnail")
assertEq(feed.thumbnailFile(latest.videoId), "youtube-IDxDpZn2-OQ.jpg", "thumb file")

local missing, missingErr = feed.fromVideosHtml("youtube TheBlackDon")
assertEq(missing, nil, "empty page result")
assertEq(missingErr, "YouTube videos page had no videos", "empty page error")

print("test_youtube_feed ok")
