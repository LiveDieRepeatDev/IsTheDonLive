--!nonstrict
-- Latest regular YouTube upload from the public videos page. No API key.
-- The videos tab excludes current and past live streams. The page is large,
-- so this uses plain string scans instead of patterns.

local M = {}

M.CHANNEL = "TheBlackDon"
M.CHANNEL_ID = "UCrQTCWlRKkDPFW9eympklkQ"
M.VIDEOS_URL = "https://www.youtube.com/@TheBlackDon/videos"

local function unescape(text)
	if type(text) ~= "string" then
		return text
	end
	text = string.gsub(text, "\\u0026", "&")
	text = string.gsub(text, "&amp;", "&")
	text = string.gsub(text, "&quot;", '"')
	text = string.gsub(text, "&#39;", "'")
	text = string.gsub(text, "&apos;", "'")
	text = string.gsub(text, "&lt;", "<")
	text = string.gsub(text, "&gt;", ">")
	return text
end

local function afterMarker(text, marker, from)
	local start = string.find(text, marker, from or 1, true)
	if start == nil then
		return nil
	end
	return start + #marker
end

local function readUntil(text, start, stop)
	if start == nil then
		return nil
	end
	local finish = string.find(text, stop, start, true)
	if finish == nil or finish <= start then
		return nil
	end
	return string.sub(text, start, finish - 1)
end

local function readVideoId(text, start)
	if start == nil then
		return nil
	end
	local finish = start
	local length = #text
	while finish <= length do
		local byte = string.byte(text, finish)
		local ok = (byte >= 48 and byte <= 57)
			or (byte >= 65 and byte <= 90)
			or (byte >= 97 and byte <= 122)
			or byte == 45
			or byte == 95
		if not ok then
			break
		end
		finish = finish + 1
	end
	if finish - start < 8 then
		return nil
	end
	return string.sub(text, start, finish - 1)
end

function M.watchUrl(videoId)
	if type(videoId) == "string" and videoId ~= "" then
		return "https://www.youtube.com/watch?v=" .. videoId
	end
	return nil
end

function M.thumbnailUrl(videoId)
	if type(videoId) == "string" and videoId ~= "" then
		return "https://i.ytimg.com/vi/" .. videoId .. "/hqdefault.jpg"
	end
	return nil
end

function M.thumbnailFile(videoId)
	if type(videoId) == "string" and videoId ~= "" then
		return "youtube-" .. videoId .. ".jpg"
	end
	return nil
end

local function chunkIsLive(chunk)
	return string.find(chunk, '"text":"LIVE"', 1, true) ~= nil
		or string.find(chunk, "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE", 1, true) ~= nil
		or string.find(chunk, '"text":"Upcoming"', 1, true) ~= nil
end

local function videoFromChunk(chunk)
	local videoId = readVideoId(chunk, afterMarker(chunk, "/vi/"))
	if videoId == nil then
		return nil
	end
	local title = readUntil(chunk, afterMarker(chunk, '"lockupMetadataViewModel":{"title":{"content":"'), '"')
	return {
		videoId = videoId,
		title = unescape(title),
		published = nil,
		thumbnailUrl = M.thumbnailUrl(videoId),
		watchUrl = M.watchUrl(videoId),
		thumbnailPath = nil,
	}
end

-- Walk videos-tab cards and return the first one that is not a live stream.
function M.fromVideosHtml(html)
	if type(html) ~= "string" or html == "" then
		return nil, "YouTube videos page was empty"
	end
	local looksLikeChannel = string.find(html, M.CHANNEL, 1, true) ~= nil
		or string.find(html, M.CHANNEL_ID, 1, true) ~= nil
	if not looksLikeChannel then
		return nil, "YouTube videos page was not recognized"
	end

	local from = 1
	local sawCard = false
	while true do
		local start = string.find(html, '"lockupViewModel"', from, true)
		if start == nil then
			break
		end
		sawCard = true
		local nextStart = string.find(html, '"lockupViewModel"', start + 16, true)
		local chunk = string.sub(html, start, (nextStart or (#html + 1)) - 1)
		if not chunkIsLive(chunk) then
			local video = videoFromChunk(chunk)
			if video ~= nil then
				return video
			end
		end
		if nextStart == nil then
			break
		end
		from = nextStart
	end

	if not sawCard then
		return nil, "YouTube videos page had no videos"
	end
	return nil, "YouTube videos page had no regular videos"
end

return M
