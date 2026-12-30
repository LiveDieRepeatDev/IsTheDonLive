--!nonstrict
-- Bar widget: gray profile picture when offline, color picture with a LIVE
-- banner when theblack_don is streaming. Left click opens the channel;
-- while live, that click opens the stream in the default browser.

local icons = require("./lib/icons.luau")
local twitch = require("./lib/twitch.luau")

local STATE_KEY = "don_live"
local REQUEST_KEY = "don_live_request"

local snapshot = noctalia.state.get(STATE_KEY)

local function request(action)
	local prev = noctalia.state.get(REQUEST_KEY)
	local nonce = (type(prev) == "table" and tonumber(prev.nonce) or 0) + 1
	noctalia.state.set(REQUEST_KEY, { nonce = nonce, action = action })
end

local function latestIsLive()
	return snapshot ~= nil and snapshot.live == true
end

local function openInBrowser(url)
	local launched = noctalia.runAsync({ "xdg-open", url })
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.open_failed"))
	end
end

local function statusLabel()
	if snapshot == nil then
		return noctalia.tr("status.idle")
	end
	local phase = snapshot.phase
	if phase == "checking" and snapshot.checkedAtMs == nil then
		return noctalia.tr("status.checking")
	elseif phase == "offline" then
		return noctalia.tr("status.offline")
	elseif phase == "error" then
		return snapshot.error or noctalia.tr("status.error")
	elseif snapshot.live == true then
		return noctalia.tr("status.live")
	elseif phase == "ready" or snapshot.checkedAtMs ~= nil then
		return noctalia.tr("status.not_live")
	end
	return noctalia.tr("status.idle")
end

local function render()
	local live = snapshot ~= nil and snapshot.live == true
	local path = nil
	if snapshot ~= nil then
		path = icons.pick(live, {
			live = snapshot.liveIcon,
			offline = snapshot.offlineIcon,
			avatar = snapshot.avatarPath,
		})
	end

	if path ~= nil then
		barWidget.setImage(path, true, 24, 24)
		barWidget.setText("")
	else
		barWidget.setGlyph("brand-twitch")
		if live then
			barWidget.setGlyphColor("error")
		else
			barWidget.setGlyphColor("on_surface_variant")
		end
		barWidget.setText("")
	end

	local rows = {
		{ key = noctalia.tr("tooltip.channel"), value = "theblack_don" },
		{ key = noctalia.tr("tooltip.status"), value = statusLabel() },
	}
	if snapshot ~= nil and snapshot.live == true then
		if snapshot.title ~= nil and snapshot.title ~= "" then
			table.insert(rows, { key = noctalia.tr("tooltip.title"), value = snapshot.title })
		end
		if snapshot.game ~= nil and snapshot.game ~= "" then
			table.insert(rows, { key = noctalia.tr("tooltip.game"), value = snapshot.game })
		end
		if snapshot.viewers ~= nil then
			table.insert(rows, { key = noctalia.tr("tooltip.viewers"), value = tostring(snapshot.viewers) })
		end
	end
	if snapshot ~= nil and snapshot.checkedAtMs ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.checked"),
			value = noctalia.formatTime("{:%Y-%m-%d %H:%M}", math.floor(snapshot.checkedAtMs / 1000)),
		})
	end
	if snapshot ~= nil and snapshot.intervalSeconds ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.interval"),
			value = noctalia.tr("tooltip.interval_seconds", { seconds = snapshot.intervalSeconds }),
		})
	end
	if latestIsLive() then
		table.insert(rows, { key = "", value = noctalia.tr("tooltip.hint_live") })
	else
		table.insert(rows, { key = "", value = noctalia.tr("tooltip.hint") })
	end
	barWidget.setTooltip(rows)
end

noctalia.state.watch(STATE_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

function update()
	render()
end

function onClick()
	local live = latestIsLive()
	-- Live: open https://www.twitch.tv/theblack_don in the default browser.
	-- Offline or unknown: open the same channel URL.
	openInBrowser(twitch.clickUrl(live))
end

function onRightClick()
	request("check")
end

noctalia.setUpdateInterval(1000)
render()
