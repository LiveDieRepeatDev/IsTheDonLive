--!nonstrict
-- Parse Twitch live status from GQL JSON tables or a channel HTML page.
-- No user API credentials: GQL uses Twitch's public web Client-ID.

local M = {}

M.CHANNEL = "theblack_don"
M.CHANNEL_URL = "https://www.twitch.tv/theblack_don"
M.GQL_URL = "https://gql.twitch.tv/gql"
-- Public Client-ID embedded in twitch.tv. Not a user secret.
M.GQL_CLIENT_ID = "kimne78kx3ncx6brgo4mv6wki5h1ko"
M.GQL_QUERY = 'query { user(login: "theblack_don") { id login displayName profileImageURL(width: 300) stream { id title type viewersCount createdAt game { name } } } }'

function M.channelPageUrl()
	return M.CHANNEL_URL
end

-- Twitch serves the live stream at the channel URL. A click while live
-- opens that stream; a click while offline opens the same channel page.
function M.clickUrl(_live)
	return M.CHANNEL_URL
end

function M.clickOpensStream(live)
	return live == true
end

local function asNumber(value)
	local n = tonumber(value)
	if n == nil then
		return nil
	end
	return n
end

function M.fromGql(decoded)
	if type(decoded) ~= "table" then
		return nil, "Twitch GQL response was not JSON"
	end
	if type(decoded.errors) == "table" and decoded.data == nil then
		return nil, "Twitch GQL returned an error"
	end
	if type(decoded.data) ~= "table" then
		return nil, "Twitch GQL response had no data"
	end
	local user = decoded.data.user
	if user == nil then
		return nil, "Twitch channel theblack_don was not found"
	end
	if type(user) ~= "table" then
		return nil, "Twitch GQL user payload was invalid"
	end

	local stream = user.stream
	local live = type(stream) == "table"
	local result = {
		ok = true,
		live = live,
		login = user.login or M.CHANNEL,
		displayName = user.displayName or user.login or M.CHANNEL,
		profileImageURL = user.profileImageURL,
		title = nil,
		game = nil,
		viewers = nil,
		startedAt = nil,
		source = "gql",
	}
	if live then
		result.title = stream.title
		result.startedAt = stream.createdAt
		result.viewers = asNumber(stream.viewersCount)
		if type(stream.game) == "table" then
			result.game = stream.game.name
		end
		if stream.type ~= nil and stream.type ~= "live" then
			-- Treat reruns and other broadcast types as not live.
			result.live = stream.type == "live"
		end
	end
	return result
end

function M.profileFromHtml(html)
	if type(html) ~= "string" then
		return nil
	end
	local url = string.match(html, 'property="og:image"%s+content="([^"]+)"')
	if url == nil then
		url = string.match(html, 'content="([^"]+)"%s+property="og:image"')
	end
	return url
end

function M.fromHtml(html)
	if type(html) ~= "string" or html == "" then
		return nil, "Twitch channel page was empty"
	end
	local looksLikeChannel = string.find(html, "twitch", 1, true) ~= nil
		or string.find(html, "og:image", 1, true) ~= nil
		or string.find(html, M.CHANNEL, 1, true) ~= nil
	if not looksLikeChannel then
		return nil, "Twitch channel page was not recognized"
	end

	local live = string.find(html, '"isLiveBroadcast":true', 1, true) ~= nil
	local title = string.match(html, 'property="og:description"%s+content="([^"]*)"')
	return {
		ok = true,
		live = live,
		login = M.CHANNEL,
		displayName = M.CHANNEL,
		profileImageURL = M.profileFromHtml(html),
		title = live and title or nil,
		game = nil,
		viewers = nil,
		startedAt = nil,
		source = "html",
	}
end

function M.iconKind(live)
	if live == true then
		return "live"
	end
	return "offline"
end

return M
