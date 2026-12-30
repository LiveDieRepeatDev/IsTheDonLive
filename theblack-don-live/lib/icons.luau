--!nonstrict
-- Choose which cached icon file the bar widget should show.

local M = {}

M.SIZE = 64
M.AVATAR_FILE = "avatar.png"
M.OFFLINE_FILE = "icon-offline.png"
M.LIVE_FILE = "icon-live.png"
M.STATE_FILE = "runtime.json"

function M.pick(live, paths)
	paths = paths or {}
	if live == true and paths.live ~= nil and paths.live ~= "" then
		return paths.live, "live"
	end
	if paths.offline ~= nil and paths.offline ~= "" then
		return paths.offline, "offline"
	end
	if paths.avatar ~= nil and paths.avatar ~= "" then
		return paths.avatar, "avatar"
	end
	return nil, "missing"
end

function M.composeArgv(python, script, src, offline, live, size)
	return {
		python,
		script,
		"--src",
		src,
		"--offline",
		offline,
		"--live",
		live,
		"--size",
		tostring(size or M.SIZE),
	}
end

return M
