--!nonstrict
-- Bar widget: gray profile picture when the preferred platform is offline,
-- color picture with a LIVE banner when that platform is streaming.
-- Left click opens the preferred platform. Hover opens the preview card.

local icons = require("./lib/icons.luau")
local platforms = require("./lib/platforms.luau")

local STATE_KEY = "don_live"
local REQUEST_KEY = "don_live_request"
local HOVER_KEY = "don_live_hover"
local PANEL_KEY = "don_live_hover_panel"
local PANEL_ID = "caleb/theblack-don-live:hover"
local OPEN_DELAY_MS = 120

local snapshot = noctalia.state.get(STATE_KEY)
local widgetHovered = false
local openAtMs = nil
local opening = false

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

local function panelOpen()
	local value = noctalia.state.get(PANEL_KEY)
	return type(value) == "table" and value.open == true
end

local function publishHover()
	noctalia.state.set(HOVER_KEY, { widget = widgetHovered })
end

local function openHoverCard()
	if panelOpen() or opening then
		return
	end
	opening = true
	noctalia.togglePanel(PANEL_ID)
end

local function maybeOpenHoverCard()
	if not widgetHovered or openAtMs == nil then
		return
	end
	if noctalia.nowMs() < openAtMs then
		return
	end
	openAtMs = nil
	openHoverCard()
end

local function openInBrowser(url)
	local launched = noctalia.runAsync({ "xdg-open", url })
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.open_failed"))
	end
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

	local face
	if path ~= nil then
		face = ui.image({
			path = path,
			width = 24,
			height = 24,
			fit = "cover",
			radius = 12,
		})
	else
		face = ui.glyph({
			name = platforms.glyph(platform),
			size = 16,
			color = live and "error" or "on_surface_variant",
		})
	end

	local container = barWidget.isVertical() and ui.column or ui.row
	barWidget.render(container({
		align = "center",
		justify = "center",
		onHover = "onIconHover",
	}, { face }))
	barWidget.clearTooltip()
end

function onIconHover(state, _key)
	widgetHovered = state == "true"
	publishHover()
	if widgetHovered then
		openAtMs = noctalia.nowMs() + OPEN_DELAY_MS
	else
		openAtMs = nil
	end
end

noctalia.state.watch(STATE_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

noctalia.state.watch(PANEL_KEY, function(value)
	if type(value) == "table" and value.open == true then
		opening = false
	elseif type(value) == "table" and value.open ~= true then
		opening = false
	end
end)

function update()
	maybeOpenHoverCard()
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

noctalia.setUpdateInterval(150)
publishHover()
render()
