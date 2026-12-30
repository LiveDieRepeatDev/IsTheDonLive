--!nonstrict
-- Bar widget: gray profile picture when the preferred platform is offline,
-- color picture with a LIVE banner when that platform is streaming.
-- Left click opens the preferred platform.

local icons = require("./lib/icons.luau")
local platforms = require("./lib/platforms.luau")

local STATE_KEY = "don_live"
local REQUEST_KEY = "don_live_request"

local snapshot = noctalia.state.get(STATE_KEY)

local function request(action)
	local prev = noctalia.state.get(REQUEST_KEY)
	local nonce = (type(prev) == "table" and tonumber(prev.nonce) or 0) + 1
	noctalia.state.set(REQUEST_KEY, { nonce = nonce, action = action })
end

local function preferredPlatform()
	return platforms.normalize(noctalia.getConfig("platform"))
end

local function platformStatus()
	local id = preferredPlatform()
	if snapshot ~= nil and type(snapshot.platforms) == "table" and type(snapshot.platforms[id]) == "table" then
		return snapshot.platforms[id]
	end
	-- Older Twitch-only snapshots still drive the default platform.
	if id == "twitch" and snapshot ~= nil then
		return {
			live = snapshot.live == true,
			title = snapshot.title,
			game = snapshot.game,
			viewers = snapshot.viewers,
			watchUrl = platforms.channelUrl("twitch"),
			error = snapshot.error,
			ok = snapshot.phase == "ready",
		}
	end
	return platforms.emptyStatus(id)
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
	local status = platformStatus()
	if phase == "checking" and snapshot.checkedAtMs == nil then
		return noctalia.tr("status.checking")
	elseif phase == "offline" then
		return noctalia.tr("status.offline")
	elseif status ~= nil and status.ok ~= true and status.error ~= nil then
		return status.error
	elseif phase == "error" then
		return snapshot.error or noctalia.tr("status.error")
	elseif status ~= nil and status.live == true then
		return noctalia.tr("status.live")
	elseif phase == "ready" or snapshot.checkedAtMs ~= nil then
		return noctalia.tr("status.not_live")
	end
	return noctalia.tr("status.idle")
end

local function render()
	local platform = preferredPlatform()
	local status = platformStatus()
	local live = status ~= nil and status.live == true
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
		barWidget.setGlyph(platforms.glyph(platform))
		if live then
			barWidget.setGlyphColor("error")
		else
			barWidget.setGlyphColor("on_surface_variant")
		end
		barWidget.setText("")
	end

	local rows = {
		{ key = noctalia.tr("tooltip.platform"), value = platforms.label(platform) },
		{ key = noctalia.tr("tooltip.channel"), value = platforms.info(platform).channel },
		{ key = noctalia.tr("tooltip.status"), value = statusLabel() },
	}
	if status ~= nil and status.live == true then
		if status.title ~= nil and status.title ~= "" then
			table.insert(rows, { key = noctalia.tr("tooltip.title"), value = status.title })
		end
		if status.game ~= nil and status.game ~= "" then
			table.insert(rows, { key = noctalia.tr("tooltip.game"), value = status.game })
		end
		if status.viewers ~= nil then
			table.insert(rows, { key = noctalia.tr("tooltip.viewers"), value = tostring(status.viewers) })
		end
	end
	if snapshot ~= nil and type(snapshot.platforms) == "table" then
		for _, id in ipairs(platforms.ORDER) do
			local other = snapshot.platforms[id]
			local label = noctalia.tr("status.not_live")
			if type(other) == "table" and other.live == true then
				label = noctalia.tr("status.live")
			elseif type(other) == "table" and other.ok ~= true and other.error ~= nil then
				label = noctalia.tr("status.error")
			end
			table.insert(rows, { key = platforms.label(id), value = label })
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
	if live then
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
	local platform = preferredPlatform()
	openInBrowser(platforms.clickUrl(platform, platformStatus()))
end

function onRightClick()
	request("check")
end

function onConfigChanged()
	render()
end

noctalia.setUpdateInterval(1000)
render()
