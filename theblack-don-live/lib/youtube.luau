--!nonstrict
-- Parse YouTube live status from the public /live page. No API key.
-- The live page is large, so this uses plain string scans instead of patterns.

local M = {}

M.CHANNEL = "TheBlackDon"
M.CHANNEL_ID = "UCrQTCWlRKkDPFW9eympklkQ"
M.CHANNEL_URL = "https://www.youtube.com/@TheBlackDon/live"

local function unescape(text)
	if type(text) ~= "string" then
		return text
	end
	text = string.gsub(text, "\\u0026", "&")
	text = string.gsub(text, "&amp;", "&")
	text = string.gsub(text, "&quot;", '"')
	text = string.gsub(text, "&#39;", "'")
	text = string.gsub(text, "&lt;", "<")
	text = string.gsub(text, "&gt;", ">")
	return text
end

local function asNumber(value)
	local n = tonumber(value)
	if n == nil then
		return nil
	end
	return n
end

local function afterMarker(html, marker)
	local start = string.find(html, marker, 1, true)
	if start == nil then
		return nil
	end
	return start + #marker
end

local function readUntil(html, start, stop)
	if start == nil then
		return nil
	end
	local finish = string.find(html, stop, start, true)
	if finish == nil or finish <= start then
		return nil
	end
	return string.sub(html, start, finish - 1)
end

local function readVideoId(html, start)
	if start == nil then
		return nil
	end
	local finish = start
	local length = #html
	while finish <= length do
		local byte = string.byte(html, finish)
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
	if finish == start then
		return nil
	end
	return string.sub(html, start, finish - 1)
end

function M.watchUrl(videoId)
	if type(videoId) == "string" and videoId ~= "" then
		return "https://www.youtube.com/watch?v=" .. videoId
	end
	return M.CHANNEL_URL
end

function M.videoIdFromHtml(html)
	if type(html) ~= "string" then
		return nil
	end
	local markers = {
		'rel="canonical" href="https://www.youtube.com/watch?v=',
		'property="og:url" content="https://www.youtube.com/watch?v=',
		'href="https://www.youtube.com/watch?v=',
		'"videoId":"',
	}
	for _, marker in ipairs(markers) do
		local id = readVideoId(html, afterMarker(html, marker))
		if id ~= nil and #id >= 8 then
			return id
		end
	end
	return nil
end

function M.fromHtml(html)
	if type(html) ~= "string" or html == "" then
		return nil, "YouTube live page was empty"
	end
	local looksLikeChannel = string.find(html, "youtube", 1, true) ~= nil
		or string.find(html, M.CHANNEL, 1, true) ~= nil
		or string.find(html, M.CHANNEL_ID, 1, true) ~= nil
	if not looksLikeChannel then
		return nil, "YouTube live page was not recognized"
	end

	local live = string.find(html, '"isLive":true', 1, true) ~= nil
		or string.find(html, '"isLiveNow":true', 1, true) ~= nil
	local videoId = live and M.videoIdFromHtml(html) or nil
	local title = readUntil(html, afterMarker(html, 'property="og:title" content="'), '"')
	if title == nil then
		title = readUntil(html, afterMarker(html, 'content="'), '" property="og:title"')
	end
	local viewers = readUntil(html, afterMarker(html, '"originalViewCount":"'), '"')
	local game = readUntil(html, afterMarker(html, '"category":"'), '"')

	return {
		ok = true,
		platform = "youtube",
		live = live,
		login = M.CHANNEL,
		displayName = M.CHANNEL,
		title = live and unescape(title) or nil,
		game = live and unescape(game) or nil,
		viewers = live and asNumber(viewers) or nil,
		videoId = videoId,
		watchUrl = live and M.watchUrl(videoId) or M.CHANNEL_URL,
		source = "youtube-html",
		error = nil,
	}
end

return M
