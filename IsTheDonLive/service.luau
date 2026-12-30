--!nonstrict
-- Headless checker: poll Twitch for theblack_don, cache the profile picture,
-- and publish live/offline state plus composed bar icons.

local twitch = require("./lib/twitch.luau")
local schedule = require("./lib/schedule.luau")
local icons = require("./lib/icons.luau")

local STATE_KEY = "don_live"
local REQUEST_KEY = "don_live_request"
local TICK_MS = 5000

local snapshot = {
	phase = "idle",
	live = false,
	title = nil,
	game = nil,
	viewers = nil,
	displayName = "theblack_don",
	profileImageURL = nil,
	error = nil,
	online = false,
	checkedAtMs = nil,
	intervalSeconds = schedule.DEFAULT_SECONDS,
	offlineIcon = nil,
	liveIcon = nil,
	avatarPath = nil,
	source = nil,
}

local lastSuccessMs = nil
local lastOnline = false
local checking = false
local probing = false
local composing = false
local deferred = false
local forceNext = false
local lastRequestNonce = 0
local lastLive = nil
local avatarUrlCached = nil

local function dataDir()
	local dir = noctalia.pluginDataDir()
	return dir
end

local function dataPath(fileName)
	local dir = dataDir()
	if dir == nil then
		return nil
	end
	return dir .. "/" .. fileName
end

local function persist()
	local path = dataPath(icons.STATE_FILE)
	if path == nil then
		return
	end
	local encoded = noctalia.json.encode({
		intervalSeconds = snapshot.intervalSeconds,
		live = snapshot.live,
		title = snapshot.title,
		game = snapshot.game,
		viewers = snapshot.viewers,
		displayName = snapshot.displayName,
		profileImageURL = snapshot.profileImageURL,
		checkedAtMs = snapshot.checkedAtMs,
		phase = snapshot.phase,
		error = snapshot.error,
		source = snapshot.source,
		offlineIcon = snapshot.offlineIcon,
		liveIcon = snapshot.liveIcon,
		avatarPath = snapshot.avatarPath,
	})
	if encoded ~= nil then
		noctalia.writeFile(path, encoded)
	end
end

local function publish()
	noctalia.state.set(STATE_KEY, snapshot)
	persist()
end

local function setPhase(phase, err)
	snapshot.phase = phase
	snapshot.error = err
	publish()
end

local function configuredInterval()
	return schedule.clampSeconds(noctalia.getConfig("check_interval_seconds"))
end

local function shellOffline()
	return noctalia.getSetting("shell.offline_mode") == true
end

local function localRouteOnline()
	local text = noctalia.readFile("/proc/net/route")
	if text == nil then
		return true
	end
	for line in string.gmatch(text, "[^\n]+") do
		local _iface, dest = string.match(line, "^(%S+)%s+(%S+)")
		if dest == "00000000" then
			return true
		end
	end
	return false
end

local function maybeNotify(live)
	if noctalia.getConfig("notify_when_live") ~= true then
		lastLive = live
		return
	end
	if live and lastLive == false then
		noctalia.notify(noctalia.tr("notify.live.title"), noctalia.tr("notify.live.body"))
	end
	lastLive = live
end

local function applyResult(result)
	snapshot.live = result.live == true
	snapshot.title = result.title
	snapshot.game = result.game
	snapshot.viewers = result.viewers
	snapshot.displayName = result.displayName or snapshot.displayName
	if result.profileImageURL ~= nil and result.profileImageURL ~= "" then
		snapshot.profileImageURL = result.profileImageURL
	end
	snapshot.source = result.source
	snapshot.checkedAtMs = noctalia.nowMs()
	lastSuccessMs = snapshot.checkedAtMs
	deferred = false
	snapshot.online = true
	setPhase("ready", nil)
	maybeNotify(snapshot.live)
end

local function refreshIcons(thenDone)
	local dir = dataDir()
	if dir == nil then
		thenDone(false, "plugin data directory unavailable")
		return
	end
	local avatar = dataPath(icons.AVATAR_FILE)
	local offline = dataPath(icons.OFFLINE_FILE)
	local live = dataPath(icons.LIVE_FILE)
	if avatar == nil or not noctalia.fileExists(avatar) then
		thenDone(false, "profile picture is not cached yet")
		return
	end
	if not noctalia.commandExists("python3") then
		thenDone(false, "python3 not found; needed to gray out the profile picture")
		return
	end
	local pluginDir = noctalia.pluginDir()
	if pluginDir == nil then
		thenDone(false, "plugin directory unavailable")
		return
	end
	composing = true
	local argv = icons.composeArgv("python3", pluginDir .. "/compose.py", avatar, offline, live, icons.SIZE)
	local launched = noctalia.runAsync(argv, function(result)
		composing = false
		if result.timedOut or result.exitCode ~= 0 then
			local err = result.stderr
			if err == nil or err == "" then
				err = "icon compose failed"
			end
			thenDone(false, err)
			return
		end
		snapshot.avatarPath = avatar
		snapshot.offlineIcon = offline
		snapshot.liveIcon = live
		publish()
		thenDone(true, nil)
	end, 15000)
	if not launched then
		composing = false
		thenDone(false, "could not start python3 compose.py")
	end
end

local function ensureAvatar(url, thenDone)
	local dest = dataPath(icons.AVATAR_FILE)
	if dest == nil then
		thenDone(false, "plugin data directory unavailable")
		return
	end
	local needDownload = url ~= nil and url ~= "" and (url ~= avatarUrlCached or not noctalia.fileExists(dest))
	if not needDownload then
		if noctalia.fileExists(dest) then
			refreshIcons(thenDone)
		else
			thenDone(false, "no profile picture URL")
		end
		return
	end
	local launched = noctalia.download(url, dest, function(ok)
		if not ok then
			if noctalia.fileExists(dest) then
				refreshIcons(thenDone)
			else
				thenDone(false, "could not download the Twitch profile picture")
			end
			return
		end
		avatarUrlCached = url
		refreshIcons(thenDone)
	end)
	if not launched then
		thenDone(false, "could not start profile picture download")
	end
end

local function finishWithResult(result)
	checking = false
	applyResult(result)
	ensureAvatar(result.profileImageURL or snapshot.profileImageURL, function(ok, err)
		if not ok then
			noctalia.log("theblack_don icon refresh: " .. tostring(err))
			if snapshot.offlineIcon == nil then
				snapshot.error = err
				publish()
			end
		end
	end)
end

local function failCheck(err)
	checking = false
	if snapshot.online then
		setPhase("error", err)
	else
		deferred = true
		setPhase("offline", nil)
	end
end

local function fallbackHtml()
	local launched = noctalia.http({
		url = twitch.channelPageUrl(),
		method = "GET",
		follow_redirects = true,
		headers = {
			"Accept: text/html",
			"User-Agent: Mozilla/5.0 (X11; Linux x86_64) IsTheDonLive/1.0",
		},
	}, function(res)
		if res == nil or res.ok ~= true or res.status ~= 200 then
			failCheck("Twitch live check failed")
			return
		end
		local result, err = twitch.fromHtml(res.body)
		if result == nil then
			failCheck(err or "could not parse the Twitch channel page")
			return
		end
		finishWithResult(result)
	end)
	if not launched then
		failCheck("could not start Twitch channel page request")
	end
end

local function runCheck()
	if checking or composing then
		return
	end
	checking = true
	setPhase("checking", snapshot.error)
	local launched = noctalia.http({
		url = twitch.GQL_URL,
		method = "POST",
		follow_redirects = true,
		headers = {
			"Client-Id: " .. twitch.GQL_CLIENT_ID,
			"Content-Type: application/json",
			"Accept: application/json",
		},
		body = noctalia.json.encode({ query = twitch.GQL_QUERY }),
	}, function(res)
		if res ~= nil and res.ok == true and res.status == 200 then
			local decoded = noctalia.json.decode(res.body)
			local result, err = twitch.fromGql(decoded)
			if result ~= nil then
				finishWithResult(result)
				return
			end
			noctalia.log("theblack_don GQL parse failed: " .. tostring(err) .. "; trying channel page")
		else
			noctalia.log("theblack_don GQL request failed; trying channel page")
		end
		fallbackHtml()
	end)
	if not launched then
		noctalia.log("theblack_don GQL request did not start; trying channel page")
		fallbackHtml()
	end
end

local function considerCheck(becameOnline)
	local should, reason = schedule.shouldCheck({
		online = snapshot.online,
		checking = checking or composing,
		force = forceNext,
		becameOnline = becameOnline or deferred,
		lastSuccessMs = lastSuccessMs,
		nowMs = noctalia.nowMs(),
		intervalMs = schedule.intervalMs(snapshot.intervalSeconds),
	})
	if not snapshot.online then
		deferred = true
		if snapshot.phase ~= "checking" then
			setPhase("offline", nil)
		end
		return
	end
	if should then
		forceNext = false
		noctalia.log("theblack_don live check: " .. reason)
		runCheck()
	end
end

local function setOnline(online)
	local becameOnline = online and not lastOnline
	lastOnline = online
	snapshot.online = online
	if not online then
		deferred = true
		if not checking then
			setPhase("offline", nil)
		end
		return
	end
	considerCheck(becameOnline)
end

function probeConnectivity()
	if probing then
		return
	end
	if shellOffline() then
		setOnline(false)
		return
	end
	if not localRouteOnline() then
		setOnline(false)
		return
	end
	probing = true
	local launched = noctalia.http({ url = "https://www.twitch.tv", method = "GET", follow_redirects = true }, function(res)
		probing = false
		setOnline(res ~= nil and res.ok == true)
	end)
	if not launched then
		probing = false
		setOnline(localRouteOnline() and not shellOffline())
	end
end

local function handleRequest(value)
	if type(value) ~= "table" then
		return
	end
	local nonce = tonumber(value.nonce) or 0
	if nonce <= lastRequestNonce then
		return
	end
	lastRequestNonce = nonce
	if value.action == "check" then
		forceNext = true
		if snapshot.online then
			considerCheck(false)
		else
			deferred = true
			probeConnectivity()
		end
	end
end

local function loadPersisted()
	local path = dataPath(icons.STATE_FILE)
	if path == nil then
		return
	end
	local raw = noctalia.readFile(path)
	if raw == nil or raw == "" then
		return
	end
	local decoded = noctalia.json.decode(raw)
	if type(decoded) ~= "table" then
		return
	end
	if decoded.intervalSeconds ~= nil then
		snapshot.intervalSeconds = schedule.clampSeconds(decoded.intervalSeconds)
	end
	if decoded.live ~= nil then
		snapshot.live = decoded.live == true
		lastLive = snapshot.live
	end
	snapshot.title = decoded.title
	snapshot.game = decoded.game
	snapshot.viewers = decoded.viewers
	snapshot.displayName = decoded.displayName or snapshot.displayName
	snapshot.profileImageURL = decoded.profileImageURL
	snapshot.source = decoded.source
	snapshot.offlineIcon = decoded.offlineIcon
	snapshot.liveIcon = decoded.liveIcon
	snapshot.avatarPath = decoded.avatarPath
	avatarUrlCached = decoded.profileImageURL
	if decoded.checkedAtMs ~= nil then
		snapshot.checkedAtMs = decoded.checkedAtMs
		lastSuccessMs = decoded.checkedAtMs
	end
	if decoded.phase == "ready" or decoded.phase == "error" then
		snapshot.phase = decoded.phase
		snapshot.error = decoded.error
	end
	local offline = dataPath(icons.OFFLINE_FILE)
	local live = dataPath(icons.LIVE_FILE)
	local avatar = dataPath(icons.AVATAR_FILE)
	if offline ~= nil and noctalia.fileExists(offline) then
		snapshot.offlineIcon = offline
	end
	if live ~= nil and noctalia.fileExists(live) then
		snapshot.liveIcon = live
	end
	if avatar ~= nil and noctalia.fileExists(avatar) then
		snapshot.avatarPath = avatar
	end
end

loadPersisted()
snapshot.intervalSeconds = configuredInterval()

noctalia.state.watch(REQUEST_KEY, handleRequest)
noctalia.setUpdateInterval(TICK_MS)
publish()
probeConnectivity()

function update()
	snapshot.intervalSeconds = configuredInterval()
	probeConnectivity()
	if snapshot.online then
		considerCheck(false)
	end
end

function onConfigChanged()
	snapshot.intervalSeconds = configuredInterval()
	publish()
	considerCheck(false)
end

function onResume()
	deferred = true
	lastOnline = false
	forceNext = true
	probeConnectivity()
end

function onIpc(event, _payload)
	if event == "check" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	end
end
