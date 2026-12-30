--!nonstrict
-- Platform ids, channel URLs, and click targets for Twitch, Kick, and YouTube.

local M = {}

M.DEFAULT = "twitch"
M.ORDER = { "twitch", "kick", "youtube" }
M.USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) IsTheDonLive/1.1"

M.INFO = {
	twitch = {
		id = "twitch",
		label = "Twitch",
		channel = "theblack_don",
		channelUrl = "https://www.twitch.tv/theblack_don",
		glyph = "brand-twitch",
	},
	kick = {
		id = "kick",
		label = "Kick",
		channel = "theblackdon",
		channelUrl = "https://kick.com/theblackdon",
		glyph = "brand-kick",
	},
	youtube = {
		id = "youtube",
		label = "YouTube",
		channel = "TheBlackDon",
		channelUrl = "https://www.youtube.com/@TheBlackDon/live",
		glyph = "brand-youtube",
	},
}

function M.normalize(value)
	if type(value) == "string" then
		local lowered = string.lower(value)
		if M.INFO[lowered] ~= nil then
			return lowered
		end
	end
	return M.DEFAULT
end

function M.info(platform)
	return M.INFO[M.normalize(platform)]
end

function M.label(platform)
	return M.info(platform).label
end

function M.channelUrl(platform)
	return M.info(platform).channelUrl
end

function M.glyph(platform)
	return M.info(platform).glyph
end

-- Open the live watch URL when that platform is live and one is known.
-- Otherwise open the channel page for the preferred platform.
function M.clickUrl(platform, status)
	local info = M.info(platform)
	if type(status) == "table" and status.live == true and type(status.watchUrl) == "string" and status.watchUrl ~= "" then
		return status.watchUrl
	end
	return info.channelUrl
end

function M.emptyStatus(platform)
	return {
		platform = M.normalize(platform),
		live = false,
		title = nil,
		game = nil,
		viewers = nil,
		watchUrl = M.channelUrl(platform),
		error = nil,
		ok = false,
	}
end

return M
