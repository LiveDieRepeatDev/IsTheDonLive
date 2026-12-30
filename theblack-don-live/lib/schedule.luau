--!nonstrict

local M = {}

M.DEFAULT_SECONDS = 60
M.MIN_SECONDS = 30
M.MAX_SECONDS = 300

function M.clampSeconds(value)
	local n = tonumber(value)
	if n == nil then
		return M.DEFAULT_SECONDS
	end
	n = math.floor(n)
	if n < M.MIN_SECONDS then
		return M.MIN_SECONDS
	end
	if n > M.MAX_SECONDS then
		return M.MAX_SECONDS
	end
	return n
end

function M.intervalMs(seconds)
	return M.clampSeconds(seconds) * 1000
end

function M.shouldCheck(opts)
	if opts.checking then
		return false, "already checking"
	end
	if not opts.online then
		return false, "offline"
	end
	if opts.force then
		return true, "forced"
	end
	if opts.becameOnline then
		return true, "came online"
	end
	if opts.lastSuccessMs == nil then
		return true, "first check"
	end
	local elapsed = (opts.nowMs or 0) - opts.lastSuccessMs
	if elapsed >= (opts.intervalMs or M.intervalMs(M.DEFAULT_SECONDS)) then
		return true, "interval"
	end
	return false, "waiting"
end

return M
