--!nonstrict
-- Hover card: preferred-platform status plus the latest YouTube preview.
-- Clicking the preview opens that video.

local platforms = require("./lib/platforms.luau")

local STATE_KEY = "don_live"
local HOVER_KEY = "don_live_hover"
local PANEL_KEY = "don_live_hover_panel"
local CLOSE_MS = 450
local PREVIEW_WIDTH = 308
local PREVIEW_HEIGHT = 173

local snapshot = noctalia.state.get(STATE_KEY)
local closeAtMs = nil
local panelHovered = false

local function preferredPlatform()
	return platforms.normalize(noctalia.getConfig("platform"))
end

local function statusFor(id)
	id = platforms.normalize(id)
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

local function platformStatus()
	return statusFor(preferredPlatform())
end

local function platformLive(id)
	local status = statusFor(id)
	return status ~= nil and status.live == true
end

local function hoverState()
	local value = noctalia.state.get(HOVER_KEY)
	if type(value) == "table" then
		return value
	end
	return { widget = false }
end

local function publishPanel(open)
	noctalia.state.set(PANEL_KEY, { open = open == true, hovered = panelHovered })
end

local function openInBrowser(url)
	local launched = noctalia.runAsync({ "xdg-open", url })
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.open_failed"))
	end
end

local function statusText()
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
		return noctalia.tr("status.error")
	elseif phase == "error" then
		return noctalia.tr("status.error")
	elseif status ~= nil and status.live == true then
		return noctalia.tr("status.live")
	elseif phase == "ready" or snapshot.checkedAtMs ~= nil then
		return noctalia.tr("status.not_live")
	end
	return noctalia.tr("status.idle")
end

local function latestVideo()
	if snapshot ~= nil and type(snapshot.latestYoutube) == "table" then
		return snapshot.latestYoutube
	end
	return nil
end

local function launchPlatform(id)
	if not platformLive(id) then
		return
	end
	openInBrowser(platforms.clickUrl(id, statusFor(id)))
	panel.close()
end

local function viewerCount(id)
	local status = statusFor(id)
	if status == nil or status.live ~= true or status.viewers == nil then
		return nil
	end
	local count = tonumber(status.viewers)
	if count == nil then
		return nil
	end
	return tostring(math.floor(count))
end

local function platformButton(id)
	local live = platformLive(id)
	local label = platforms.label(id)
	local selected = preferredPlatform() == id
	local count = viewerCount(id)
	local tile = {
		ui.glyph({
			name = platforms.glyph(id),
			size = 32,
			color = live and "on_surface" or "on_surface_variant",
			translateY = count ~= nil and 9 or 0,
		}),
	}
	if count ~= nil then
		table.insert(tile, ui.label({
			text = count,
			fontSize = 15,
			fontWeight = "bold",
			color = "error",
			maxLines = 1,
			translateX = 14,
			translateY = -2,
		}))
	end
	return ui.column({
		width = 72,
		height = 52,
		padding = 4,
		gap = 0,
		radius = 10,
		fill = selected and "primary_container" or "surface_container",
		align = "center",
		justify = "center",
		clip = true,
		opacity = live and 1 or 0.45,
		tooltip = live and noctalia.tr("hover.watch_on", { platform = label }) or noctalia.tr("hover.offline_on", { platform = label }),
		onClick = live and ("open" .. label) or nil,
	}, tile)
end

local function launchLatest()
	local video = latestVideo()
	if video == nil or type(video.watchUrl) ~= "string" or video.watchUrl == "" then
		return
	end
	openInBrowser(video.watchUrl)
	panel.close()
end

local function scheduleClose()
	local hover = hoverState()
	if hover.widget == true or panelHovered then
		closeAtMs = nil
		return
	end
	if closeAtMs == nil then
		closeAtMs = noctalia.nowMs() + CLOSE_MS
	end
end

local function render()
	local platform = preferredPlatform()
	local status = platformStatus()
	local live = status ~= nil and status.live == true
	local video = latestVideo()
	local children = {
		ui.row({ align = "center", justify = "space_between", gap = 8 }, {
			ui.row({ align = "center", gap = 8, flexGrow = 1 }, {
				ui.glyph({ name = platforms.glyph(platform), size = 16, color = live and "error" or "on_surface" }),
				ui.column({ gap = 1, flexGrow = 1 }, {
					ui.label({
						text = "TheBlackDon",
						fontSize = 14,
						fontWeight = "bold",
						color = "on_surface",
					}),
					ui.label({
						text = platforms.label(platform),
						fontSize = 11,
						color = "on_surface_variant",
					}),
				}),
			}),
			ui.label({
				text = statusText(),
				fontSize = 12,
				fontWeight = "bold",
				color = live and "error" or "on_surface_variant",
				maxLines = 1,
			}),
		}),
	}

	if live then
		if status.title ~= nil and status.title ~= "" then
			table.insert(children, ui.label({
				text = status.title,
				fontSize = 12,
				color = "on_surface",
				maxLines = 2,
			}))
		end
		local meta = {}
		if status.game ~= nil and status.game ~= "" then
			table.insert(meta, status.game)
		end
		if status.viewers ~= nil then
			table.insert(meta, noctalia.tr("hover.viewers", { count = status.viewers }))
		end
		if #meta > 0 then
			table.insert(children, ui.label({
				text = table.concat(meta, "  ·  "),
				fontSize = 11,
				color = "on_surface_variant",
				maxLines = 1,
			}))
		end
	end

	table.insert(children, ui.row({
		align = "center",
		justify = "space_between",
		gap = 0,
	}, {
		ui.spacer({ width = 8 }),
		platformButton("twitch"),
		ui.spacer({ flexGrow = 1 }),
		platformButton("kick"),
		ui.spacer({ flexGrow = 1 }),
		platformButton("youtube"),
		ui.spacer({ width = 8 }),
	}))

	table.insert(children, ui.separator({ spacing = 4, color = "outline_variant" }))
	table.insert(children, ui.label({
		text = noctalia.tr("hover.latest"),
		fontSize = 11,
		fontWeight = "bold",
		color = "on_surface_variant",
	}))

	if video ~= nil and type(video.thumbnailPath) == "string" and video.thumbnailPath ~= "" and noctalia.fileExists(video.thumbnailPath) then
		table.insert(children, ui.image({
			path = video.thumbnailPath,
			width = PREVIEW_WIDTH,
			height = PREVIEW_HEIGHT,
			radius = 10,
			fit = "cover",
			onClick = "openLatest",
			tooltip = noctalia.tr("hover.open_video"),
		}))
	else
		table.insert(children, ui.column({
			width = PREVIEW_WIDTH,
			height = PREVIEW_HEIGHT,
			radius = 10,
			fill = "surface_container",
			align = "center",
			justify = "center",
			onClick = video ~= nil and "openLatest" or nil,
		}, {
			ui.glyph({ name = "brand-youtube", size = 22, color = "on_surface_variant" }),
			ui.label({
				text = video ~= nil and noctalia.tr("hover.preview_pending") or noctalia.tr("hover.preview_missing"),
				fontSize = 11,
				color = "on_surface_variant",
			}),
		}))
	end

	if video ~= nil and type(video.title) == "string" and video.title ~= "" then
		table.insert(children, ui.column({ onClick = "openLatest", gap = 0 }, {
			ui.label({
				text = video.title,
				fontSize = 12,
				color = "on_surface",
				maxLines = 2,
			}),
		}))
	end

	panel.render(ui.column({
		gap = 8,
		padding = 14,
		onHover = "onPanelHover",
	}, children))
end

function onPanelHover(state, _key)
	panelHovered = state == "true"
	publishPanel(true)
	if panelHovered then
		closeAtMs = nil
	else
		scheduleClose()
	end
end

function openLatest()
	launchLatest()
end

function openTwitch()
	launchPlatform("twitch")
end

function openKick()
	launchPlatform("kick")
end

function openYouTube()
	launchPlatform("youtube")
end

function onOpen(_context)
	panelHovered = false
	closeAtMs = nil
	publishPanel(true)
	noctalia.setUpdateInterval(150)
	render()
end

function onClose()
	panelHovered = false
	closeAtMs = nil
	publishPanel(false)
end

function update()
	if closeAtMs ~= nil and noctalia.nowMs() >= closeAtMs then
		local hover = hoverState()
		if hover.widget ~= true and not panelHovered then
			panel.close()
			return
		end
		closeAtMs = nil
	end
	render()
end

function onConfigChanged()
	render()
end

noctalia.state.watch(STATE_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

noctalia.state.watch(HOVER_KEY, function(value)
	if type(value) == "table" and value.widget == true then
		closeAtMs = nil
	else
		scheduleClose()
	end
end)

publishPanel(false)
