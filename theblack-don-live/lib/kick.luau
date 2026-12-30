--!nonstrict
-- Parse Kick live status from the public channel API or the channel page.
-- No user API credentials. The channel page stores livestream JSON with escaped quotes.

local M = {}

M.CHANNEL = "theblackdon"
M.CHANNEL_URL = "https://kick.com/theblackdon"
M.API_URL = "https://kick.com/api/v2/channels/theblackdon"

local function asNumber(value)
	local n = tonumber(value)
	if n == nil then
		return nil
	end
	return n
end

local function unescape(text)
	if type(text) ~= "string" then
		return text
	end
	text = string.gsub(text, "\\u0026", "&")
	text = string.gsub(text, "\\/", "/")
	return text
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

local function readDigits(html, start)
	if start == nil then
		return nil
	end
	local finish = start
	local length = #html
	while finish <= length do
		local byte = string.byte(html, finish)
		if byte < 48 or byte > 57 then
			break
		end
		finish = finish + 1
	end
	if finish == start then
		return nil
	end
	return string.sub(html, start, finish - 1)
end

local function categoryName(livestream)
	if type(livestream) ~= "table" then
		return nil
	end
	local categories = livestream.categories
	if type(categories) == "table" then
		local first = categories[1]
		if type(first) == "table" and type(first.name) == "string" and first.name ~= "" then
			return first.name
		end
	end
	if type(livestream.category) == "table" and type(livestream.category.name) == "string" then
		return livestream.category.name
	end
	return nil
end

function M.fromApi(decoded)
	if type(decoded) ~= "table" then
		return nil, "Kick channel response was not JSON"
	end
	if decoded.slug ~= nil and string.lower(tostring(decoded.slug)) ~= M.CHANNEL then
		return nil, "Kick channel theblackdon was not found"
	end

	local livestream = decoded.livestream
	local live = type(livestream) == "table" and livestream.is_live == true
	local user = decoded.user
	local displayName = "TheBlackDon"
	if type(user) == "table" and type(user.username) == "string" and user.username ~= "" then
		displayName = user.username
	end

	local result = {
		ok = true,
		platform = "kick",
		live = live,
		login = M.CHANNEL,
		displayName = displayName,
		title = nil,
		game = nil,
		viewers = nil,
		watchUrl = M.CHANNEL_URL,
		source = "kick-api",
		error = nil,
	}
	if live then
		result.title = livestream.session_title
		result.game = categoryName(livestream)
		result.viewers = asNumber(livestream.viewer_count or livestream.viewers)
	end
	return result
end

function M.fromHtml(html)
	if type(html) ~= "string" or html == "" then
		return nil, "Kick channel page was empty"
	end
	local looksLikeChannel = string.find(html, "kick", 1, true) ~= nil
		or string.find(html, "Kick", 1, true) ~= nil
		or string.find(html, M.CHANNEL, 1, true) ~= nil
		or string.find(html, "TheBlackDon", 1, true) ~= nil
	if not looksLikeChannel then
		return nil, "Kick channel page was not recognized"
	end

	local live = string.find(html, '"is_live":true', 1, true) ~= nil
		or string.find(html, '\\"is_live\\":true', 1, true) ~= nil
		or string.find(html, '"isLiveBroadcast":true', 1, true) ~= nil
		or string.find(html, '\\"isLiveBroadcast\\":true', 1, true) ~= nil
	local title = readUntil(html, afterMarker(html, '"session_title":"'), '"')
	if title == nil then
		title = readUntil(html, afterMarker(html, '\\"session_title\\":\\"'), '\\"')
	end
	local viewers = readDigits(html, afterMarker(html, '"viewer_count":'))
	if viewers == nil then
		viewers = readDigits(html, afterMarker(html, '\\"viewer_count\\":'))
	end
	return {
		ok = true,
		platform = "kick",
		live = live,
		login = M.CHANNEL,
		displayName = "TheBlackDon",
		title = live and unescape(title) or nil,
		game = nil,
		viewers = live and asNumber(viewers) or nil,
		watchUrl = M.CHANNEL_URL,
		source = "kick-html",
		error = nil,
	}
end

return M
