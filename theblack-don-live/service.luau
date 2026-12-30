--!nonstrict
-- Headless checker: poll Twitch, Kick, and YouTube for theblack_don, cache the
-- profile picture, and publish per-platform live/offline state plus bar icons.

local twitch = require("./lib/twitch.luau")
local kick = require("./lib/kick.luau")
local youtube = require("./lib/youtube.luau")
local youtubeFeed = require("./lib/youtube_feed.luau")
local platforms = require("./lib/platforms.luau")
local schedule = require("./lib/schedule.luau")
local icons = require("./lib/icons.luau")

local STATE_KEY = "don_live"
local REQUEST_KEY = "don_live_request"
local TICK_MS = 5000
local CHECK_TIMEOUT_MS = 35000
local USER_AGENT = platforms.USER_AGENT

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
	platforms = {
		twitch = platforms.emptyStatus("twitch"),
		kick = platforms.emptyStatus("kick"),
		youtube = platforms.emptyStatus("youtube"),
	},
	latestYoutube = nil,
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
local checkGeneration = 0
local activeCheck = nil
local latestBusy = false
local lastLatestMs = nil

local function dataPath(fileName)
	local dir = noctalia.pluginDataDir()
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
		platforms = snapshot.platforms,
		latestYoutube = snapshot.latestYoutube,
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

local function livePlatformNames()
	local names = {}
	for _, id in ipairs(platforms.ORDER) do
		local status = snapshot.platforms[id]
		if type(status) == "table" and status.live == true then
			table.insert(names, platforms.label(id))
		end
	end
	return names
end

local function maybeNotify(live)
	if noctalia.getConfig("notify_when_live") ~= true then
		lastLive = live
		return
	end
	if live and lastLive == false then
		local names = livePlatformNames()
		local body = noctalia.tr("notify.live.body")
		if #names > 0 then
			body = noctalia.tr("notify.live.body_platforms", { platforms = table.concat(names, ", ") })
		end
		noctalia.notify(noctalia.tr("notify.live.title"), body)
	end
	lastLive = live
end

local function summarizePlatforms()
	local anyLive = false
	local firstLive = nil
	local anyOk = false
	local firstError = nil
	for _, id in ipairs(platforms.ORDER) do
		local status = snapshot.platforms[id]
		if type(status) == "table" then
			if status.ok == true then
				anyOk = true
			elseif firstError == nil and status.error ~= nil then
				firstError = status.error
			end
			if status.live == true then
				anyLive = true
				if firstLive == nil then
					firstLive = status
				end
			end
		end
	end
	snapshot.live = anyLive
	if firstLive ~= nil then
		snapshot.title = firstLive.title
		snapshot.game = firstLive.game
		snapshot.viewers = firstLive.viewers
		snapshot.source = firstLive.source
	else
		snapshot.title = nil
		snapshot.game = nil
		snapshot.viewers = nil
	end
	return anyOk, firstError
end

local function applyPlatforms(results, profileImageURL)
	snapshot.platforms = results
	if profileImageURL ~= nil and profileImageURL ~= "" then
		snapshot.profileImageURL = profileImageURL
	end
	snapshot.checkedAtMs = noctalia.nowMs()
	lastSuccessMs = snapshot.checkedAtMs
	deferred = false
	snapshot.online = true
	local anyOk, firstError = summarizePlatforms()
	if anyOk then
		setPhase("ready", nil)
		maybeNotify(snapshot.live)
	else
		setPhase("error", firstError or "Live check failed")
	end
end

local function refreshIcons(thenDone)
	local dir = noctalia.pluginDataDir()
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
				thenDone(false, "could not download the profile picture")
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

local function finishWithPlatforms(results, profileImageURL)
	checking = false
	activeCheck = nil
	applyPlatforms(results, profileImageURL)
	ensureAvatar(profileImageURL or snapshot.profileImageURL, function(ok, err)
		if not ok then
			noctalia.log("theblack_don icon refresh: " .. tostring(err))
			if snapshot.offlineIcon == nil then
				snapshot.error = err
				publish()
			end
		end
	end)
end

local function failedStatus(platform, err)
	local status = platforms.emptyStatus(platform)
	status.error = err
	status.ok = false
	status.live = false
	return status
end

local function responseOk(res)
	return res ~= nil and res.ok == true and res.status == 200
end

local function httpRequest(opts, done)
	local launched = noctalia.http(opts, done)
	if not launched then
		done(nil)
	end
end

local function getPage(url, accept, extraHeaders, done)
	local headers = {
		"Accept: " .. accept,
		"User-Agent: " .. USER_AGENT,
	}
	if extraHeaders ~= nil then
		for _, header in ipairs(extraHeaders) do
			table.insert(headers, header)
		end
	end
	httpRequest({
		url = url,
		method = "GET",
		follow_redirects = true,
		headers = headers,
	}, done)
end

local function finishParse(done, result, err, fallbackErr)
	if result == nil then
		done(nil, err or fallbackErr)
		return
	end
	done(result, nil)
end

local function checkTwitch(done)
	local function fallbackHtml()
		getPage(twitch.CHANNEL_URL, "text/html", nil, function(res)
			if not responseOk(res) then
				done(nil, "Twitch live check failed")
				return
			end
			local result, err = twitch.fromHtml(res.body)
			finishParse(done, result, err, "could not parse the Twitch channel page")
		end)
	end

	httpRequest({
		url = twitch.GQL_URL,
		method = "POST",
		follow_redirects = true,
		headers = {
			"Client-Id: " .. twitch.GQL_CLIENT_ID,
			"Content-Type: application/json",
			"Accept: application/json",
			"User-Agent: " .. USER_AGENT,
		},
		body = noctalia.json.encode({ query = twitch.GQL_QUERY }),
	}, function(res)
		if responseOk(res) then
			local result, err = twitch.fromGql(noctalia.json.decode(res.body))
			if result ~= nil then
				done(result, nil)
				return
			end
			noctalia.log("theblack_don GQL parse failed: " .. tostring(err) .. "; trying channel page")
		else
			noctalia.log("theblack_don GQL request failed; trying channel page")
		end
		fallbackHtml()
	end)
end

local function checkKick(done)
	local function fallbackHtml()
		getPage(kick.CHANNEL_URL, "text/html", nil, function(res)
			if not responseOk(res) then
				done(nil, "Kick live check failed")
				return
			end
			local result, err = kick.fromHtml(res.body)
			finishParse(done, result, err, "could not parse the Kick channel page")
		end)
	end

	getPage(kick.API_URL, "application/json", nil, function(res)
		if responseOk(res) then
			local result, err = kick.fromApi(noctalia.json.decode(res.body))
			if result ~= nil then
				done(result, nil)
				return
			end
			noctalia.log("theblack_don Kick API parse failed: " .. tostring(err) .. "; trying channel page")
		else
			noctalia.log("theblack_don Kick API request failed; trying channel page")
		end
		fallbackHtml()
	end)
end

local function checkYoutube(done)
	getPage(youtube.CHANNEL_URL, "text/html", { "Accept-Language: en-US,en;q=0.9" }, function(res)
		if not responseOk(res) then
			done(nil, "YouTube live check failed")
			return
		end
		local result, err = youtube.fromHtml(res.body)
		finishParse(done, result, err, "could not parse the YouTube live page")
	end)
end

local function publishLatest(video)
	snapshot.latestYoutube = video
	publish()
end

local function cacheThumbnail(video)
	local fileName = youtubeFeed.thumbnailFile(video.videoId)
	local dest = fileName and dataPath(fileName) or nil
	if dest ~= nil and noctalia.fileExists(dest) then
		video.thumbnailPath = dest
		publishLatest(video)
		return
	end
	if dest == nil or type(video.thumbnailUrl) ~= "string" or video.thumbnailUrl == "" then
		publishLatest(video)
		return
	end
	local launched = noctalia.download(video.thumbnailUrl, dest, function(ok)
		if ok then
			video.thumbnailPath = dest
		else
			noctalia.log("theblack_don youtube thumbnail download failed")
		end
		publishLatest(video)
	end)
	if not launched then
		publishLatest(video)
	end
end

local function refreshLatest()
	if latestBusy or not snapshot.online then
		return
	end
	local intervalMs = schedule.intervalMs(snapshot.intervalSeconds)
	if lastLatestMs ~= nil and (noctalia.nowMs() - lastLatestMs) < intervalMs then
		return
	end
	latestBusy = true
	getPage(youtubeFeed.VIDEOS_URL, "text/html", { "Accept-Language: en-US,en;q=0.9" }, function(res)
		latestBusy = false
		if not responseOk(res) then
			noctalia.log("theblack_don youtube videos page failed")
			return
		end
		local video, err = youtubeFeed.fromVideosHtml(res.body)
		if video == nil then
			noctalia.log("theblack_don youtube videos parse failed: " .. tostring(err))
			return
		end
		lastLatestMs = noctalia.nowMs()
		local previous = snapshot.latestYoutube
		if type(previous) == "table" and previous.videoId == video.videoId and type(previous.thumbnailPath) == "string" then
			video.thumbnailPath = previous.thumbnailPath
			publishLatest(video)
			return
		end
		cacheThumbnail(video)
	end)
end

local function finishActiveCheck(generation)
	if activeCheck == nil or activeCheck.generation ~= generation then
		return
	end
	if activeCheck.remaining > 0 then
		return
	end
	local results = activeCheck.results
	local profileImageURL = activeCheck.profileImageURL
	finishWithPlatforms(results, profileImageURL)
end

local function expireActiveCheck()
	if not checking or activeCheck == nil then
		return
	end
	local started = activeCheck.startedMs or 0
	if (noctalia.nowMs() - started) < CHECK_TIMEOUT_MS then
		return
	end
	noctalia.log("theblack_don live check timed out")
	for _, id in ipairs(platforms.ORDER) do
		if activeCheck.results[id] == nil then
			activeCheck.results[id] = failedStatus(id, "Live check timed out")
		end
	end
	activeCheck.remaining = 0
	finishActiveCheck(activeCheck.generation)
end

local function runCheck()
	if checking or composing then
		return
	end
	checking = true
	checkGeneration = checkGeneration + 1
	local generation = checkGeneration
	activeCheck = {
		generation = generation,
		remaining = 3,
		results = {},
		profileImageURL = snapshot.profileImageURL,
		startedMs = noctalia.nowMs(),
	}
	setPhase("checking", snapshot.error)
	refreshLatest()

	local function oneDone(platform, result, err)
		if activeCheck == nil or activeCheck.generation ~= generation then
			return
		end
		if result ~= nil then
			result.ok = true
			result.error = nil
			activeCheck.results[platform] = result
			if platform == "twitch" and result.profileImageURL ~= nil and result.profileImageURL ~= "" then
				activeCheck.profileImageURL = result.profileImageURL
			end
			if platform == "twitch" and result.displayName ~= nil and result.displayName ~= "" then
				snapshot.displayName = result.displayName
			end
		else
			activeCheck.results[platform] = failedStatus(platform, err or "Live check failed")
			noctalia.log("theblack_don " .. platform .. " check failed: " .. tostring(err))
		end
		activeCheck.remaining = activeCheck.remaining - 1
		finishActiveCheck(generation)
	end

	checkTwitch(function(result, err)
		oneDone("twitch", result, err)
	end)
	checkKick(function(result, err)
		oneDone("kick", result, err)
	end)
	checkYoutube(function(result, err)
		oneDone("youtube", result, err)
	end)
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
	if online then
		refreshLatest()
	end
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
	local probeUrls = {
		"https://www.twitch.tv",
		"https://kick.com",
		"https://www.youtube.com",
	}
	local function probeAt(index)
		local url = probeUrls[index]
		if url == nil then
			probing = false
			setOnline(false)
			return
		end
		local launched = noctalia.http({
			url = url,
			method = "GET",
			follow_redirects = true,
			headers = { "User-Agent: " .. USER_AGENT },
		}, function(res)
			if res ~= nil and res.ok == true then
				probing = false
				setOnline(true)
				return
			end
			probeAt(index + 1)
		end)
		if not launched then
			probing = false
			setOnline(localRouteOnline() and not shellOffline())
		end
	end
	probeAt(1)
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
	if type(decoded.latestYoutube) == "table" and type(decoded.latestYoutube.videoId) == "string" then
		snapshot.latestYoutube = decoded.latestYoutube
		local thumb = decoded.latestYoutube.thumbnailPath
		if type(thumb) == "string" and thumb ~= "" and not noctalia.fileExists(thumb) then
			snapshot.latestYoutube.thumbnailPath = nil
		end
	end
	if type(decoded.platforms) == "table" then
		for _, id in ipairs(platforms.ORDER) do
			if type(decoded.platforms[id]) == "table" then
				snapshot.platforms[id] = decoded.platforms[id]
			end
		end
	elseif decoded.live ~= nil then
		-- Older Twitch-only snapshots still light the default platform.
		snapshot.platforms.twitch = {
			platform = "twitch",
			live = decoded.live == true,
			title = decoded.title,
			game = decoded.game,
			viewers = decoded.viewers,
			watchUrl = twitch.CHANNEL_URL,
			source = decoded.source,
			ok = true,
			error = nil,
		}
	end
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
	expireActiveCheck()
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
	refreshLatest()
end

function onIpc(event, _payload)
	if event == "check" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	end
end
