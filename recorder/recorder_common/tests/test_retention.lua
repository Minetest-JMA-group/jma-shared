-- Retention's file recognition, ordering, limits, and protection of open files.
local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/tests/[^/]+$") or ".."
local mocklib = dofile(root .. "/tests/mocklib.lua")
local world = (os.getenv("TMPDIR") or "/tmp") .. "/recorder_common_tests/retention"
os.execute("rm -rf " .. world)
os.execute("mkdir -p " .. world .. "/recordings")
local mock = mocklib.new({modpaths = {recorder_common = root}, world = world})
core = mock.core
recorder, recorder_replay = nil, nil
dofile(root .. "/init.lua")
local common = recorder_common
local checks = 0
local function check(ok, message)
	assert(ok, message)
	checks = checks + 1
	print("  ok - " .. message)
end
local files = {}
local function clear()
	for _, path in ipairs(files) do
		for _, suffix in ipairs({"", "-wal", "-shm"}) do os.remove(path .. suffix) end
	end
	files = {}
	for _, key in ipairs({"count", "size_mb", "age"}) do
		common.settings:reset("recorder.retention_" .. key)
	end
	recorder, recorder_replay = nil, nil
end
local function write(path, data)
	local f = assert(io.open(path, "wb")); assert(f:write(data)); f:close()
end
local function fixture(name, extra)
	local path = world .. "/recordings/" .. name .. ".sqlite"
	files[#files + 1] = path
	-- The on-disk identity checked by retention is independent of SQL tables.
	write(path, "SQLite format 3\0" .. string.rep("\0", 52) .. "JMAR" .. (extra or ""))
	return path
end
-- Count Lua-level file work separately from the mocked engine's metadata queries.
local function trace_prune(run)
	local open, statx = io.open, core.statx
	local calls = {opens = {}, reads = 0, seeks = 0, closes = 0, stats = {}}
	io.open = function(path, ...)
		calls.opens[path] = (calls.opens[path] or 0) + 1
		local file, err = open(path, ...)
		if not file then return nil, err end
		return {
			read = function(_, ...)
				calls.reads = calls.reads + 1
				return file:read(...)
			end,
			seek = function(_, ...)
				calls.seeks = calls.seeks + 1
				if calls.fail_seek == path then return nil, "simulated seek failure" end
				return file:seek(...)
			end,
			close = function()
				calls.closes = calls.closes + 1
				return file:close()
			end,
		}
	end
	core.statx = function(path, mask)
		assert(mask == STATX_SIZE, "sidecars request size only")
		calls.stats[#calls.stats + 1] = path
		if calls.no_size == path then return {} end
		return statx(path, mask)
	end
	local ok, result = pcall(run, calls)
	io.open, core.statx = open, statx
	assert(ok, result)
	return calls, result
end

local old = fixture("z-map-20260101T000000Z")
local newest = fixture("a-map-20260103T000000Z")
local middle = fixture("m-map-20260102T000000Z")
check(common.retention.prune() == 0 and common.file_exists(old), "all limits are disabled by default")
common.settings:set("recorder.retention_count", "2")
check(common.retention.prune() == 1 and not common.file_exists(old), "oldest means timestamp, not map-name order")
check(common.file_exists(newest) and common.file_exists(middle), "the newest two recordings remain")
clear()
old = fixture("old-20260101T000000Z")
middle = fixture("middle-20260102T000000Z")
newest = fixture("new-20260103T000000Z")
recorder = {list = function() return {{path = old}} end}
recorder_replay = {sessions = {list = function() return {{path = world .. "/recordings/./middle-20260102T000000Z.sqlite"}} end}}
common.settings:set("recorder.retention_count", "1")
check(common.retention.prune() == 1 and not common.file_exists(newest), "in-use recordings are protected even when the quota cannot be met")
check(common.file_exists(old) and common.file_exists(middle), "capture and replay paths are both protected")
recorder, recorder_replay = nil, nil
check(common.retention.prune() == 1 and not common.file_exists(old), "an unprotected recording becomes eligible on the next cleanup")
clear()
old = fixture("old-20260101T000000Z")
newest = fixture("new-20260103T000000Z")
write(old .. "-wal", string.rep("x", 1024))
write(old .. "-shm", string.rep("x", 128))
common.settings:set("recorder.retention_size_mb", tostring(200 / (1024 * 1024)))
check(common.retention.prune() == 1 and not common.file_exists(old), "sidecars count toward the storage budget")
check(not common.file_exists(old .. "-wal") and not common.file_exists(old .. "-shm"), "sidecars are deleted with their recording")
check(common.file_exists(newest), "the smaller newest recording fits the budget")
clear()
old = fixture("old-20260101T000000Z")
middle = fixture("middle-20260102T000000Z")
newest = fixture("new-20260103T000000Z")
local foreign = fixture("foreign-20260101T000000Z")
write(foreign, "not a recording")
local renamed = fixture("unrecognized-name")
common.settings:set("recorder.retention_age", "1d")
common.settings:set("recorder.retention_count", "1")
-- Jan 3 2026 12:00 UTC: first delete Jan 1 and Jan 2 by age, leaving Jan 3.
check(common.retention.prune(1767441600) == 2, "age and count limits are applied together")
check(common.file_exists(newest), "age is measured from the UTC recording start time")
check(common.file_exists(foreign) and common.file_exists(renamed), "foreign files and unrecognized names are untouched")
clear()
old = fixture("old-20200101T000000Z")
common.settings:set("recorder.retention_age", "1d")
mock.step(60)
check(not common.file_exists(old), "periodic cleanup expires recordings without a new match")
clear()
old = fixture("old-20200101T000000Z")
common.settings:set("recorder.retention_age", "1d")
dofile(root .. "/retention.lua")
check(not common.file_exists(old), "load-time cleanup applies enabled retention defaults")
clear()
old = fixture("old-20260101T000000Z")
middle = fixture("middle-20260102T000000Z")
newest = fixture("new-20260103T000000Z")
common.settings:set("recorder.retention_count", "1")
local remove = os.remove
os.remove = function(path)
	if path == old then return nil, "simulated deletion failure" end
	return remove(path)
end
local removed = common.retention.prune()
os.remove = remove
check(removed == 2 and common.file_exists(old), "failed deletions remain counted while cleanup tries other eligible files")
check(#mock.logs > 0 and mock.logs[#mock.logs].message:find("retention", 1, true), "cleanup reports its outcome")
clear()
old = fixture("leap-20240229T235959Z-2")
local invalid = fixture("invalid-20240230T235959Z")
common.settings:set("recorder.retention_age", "1s")
check(common.retention.prune(1709251200) == 0, "a leap-day recording remains at the exact age boundary")
check(common.retention.prune(1709251201) == 1 and not common.file_exists(old),
	"leap-day dates and generated collision suffixes have the correct UTC age")
check(common.file_exists(invalid), "invalid calendar timestamps are not eligible")
clear()
old = fixture("same-20260101T000000Z")
middle = fixture("same-20260101T000000Z-2")
newest = fixture("same-20260101T000000Z-10")
common.settings:set("recorder.retention_count", "1")
check(common.retention.prune() == 2 and common.file_exists(newest),
	"same-second filename collisions are ordered by their numeric sequence")
clear()
-- Match the 84-recording directory seen in the lag capture.
for i = 1, 84 do fixture(string.format("map%02d-20260101T000000Z", i)) end
common.settings:set("recorder.retention_count", "100")
local calls, result = trace_prune(function() return common.retention.prune() end)
check(result == 0 and calls.reads == 84 and calls.closes == 84,
	"count-only cleanup reads and closes each database once")
check(calls.seeks == 0 and #calls.stats == 0,
	"count-only cleanup does not seek or query sidecar metadata")
local opens = 0
for _, count in pairs(calls.opens) do opens = opens + count end
check(opens == 84, "84 recordings require 84 open attempts instead of 336")
common.settings:reset("recorder.retention_count")
common.settings:set("recorder.retention_age", "1d")
calls, result = trace_prune(function() return common.retention.prune(1767268800) end)
check(result == 0 and calls.reads == 84 and calls.closes == 84
	and calls.seeks == 0 and #calls.stats == 0,
	"age-only cleanup validates headers without measuring files")
common.settings:set("recorder.retention_size_mb", "1")
write(files[1] .. "-wal", string.rep("x", 1024))
write(files[1] .. "-shm", string.rep("x", 128))
calls, result = trace_prune(function() return common.retention.prune(1767268800) end)
check(result == 0 and calls.reads == 84 and calls.seeks == 84 and calls.closes == 84,
	"size cleanup reuses each database handle for its header and size")
check(#calls.stats == 168, "size cleanup stats both sidecars, including missing ones")
local single_open = true
for _, path in ipairs(files) do
	if calls.opens[path] ~= 1 or calls.opens[path .. "-wal"] or calls.opens[path .. "-shm"] then
		single_open = false
	end
end
check(single_open, "size cleanup opens each database once and never opens its sidecars")
clear()
old = fixture("seek-failure-20260101T000000Z")
common.settings:set("recorder.retention_size_mb", tostring(1 / (1024 * 1024)))
calls, result = trace_prune(function(trace)
	trace.fail_seek = old
	return common.retention.prune()
end)
check(result == 0 and common.file_exists(old) and calls.closes == 1 and #calls.stats == 0,
	"a failed database seek closes the handle and leaves the recording untouched")
clear()
old = fixture("unavailable-size-20260101T000000Z")
common.settings:set("recorder.retention_size_mb", tostring(1 / (1024 * 1024)))
calls, result = trace_prune(function(trace)
	trace.no_size = old .. "-wal"
	return common.retention.prune()
end)
check(result == 0 and common.file_exists(old),
	"unavailable sidecar size is not treated as an empty sidecar")
clear()
local foreign_header = fixture("foreign-header-20260101T000000Z")
write(foreign_header, "not a recording")
common.settings:set("recorder.retention_size_mb", "1")
calls, result = trace_prune(function() return common.retention.prune() end)
check(result == 0 and calls.closes == 1 and calls.seeks == 0 and #calls.stats == 0,
	"a foreign header is closed without seeking or querying sidecars")
clear()
old = fixture("fallback-old-20260101T000000Z")
newest = fixture("fallback-new-20260103T000000Z")
write(old .. "-wal", string.rep("x", 1024))
write(old .. "-shm", string.rep("x", 128))
common.settings:set("recorder.retention_size_mb", tostring(200 / (1024 * 1024)))
local statx_size = STATX_SIZE
calls, result = trace_prune(function()
	core.statx, STATX_SIZE = nil, nil
	return common.retention.prune()
end)
STATX_SIZE = statx_size
check(result == 1 and not common.file_exists(old) and common.file_exists(newest),
	"without statx, sidecars still count toward the size budget and missing sidecars are harmless")
check(#calls.stats == 0 and calls.reads == 2 and calls.seeks == 4 and calls.closes == 4,
	"fallback closes each opened handle and reuses database handles")
check(calls.opens[old] == 1 and calls.opens[old .. "-wal"] == 1 and calls.opens[old .. "-shm"] == 1,
	"fallback opens each existing sidecar once")
clear()
old = fixture("fallback-seek-20260101T000000Z")
write(old .. "-wal", "sidecar")
common.settings:set("recorder.retention_size_mb", tostring(1 / (1024 * 1024)))
calls, result = trace_prune(function(trace)
	core.statx = nil
	trace.fail_seek = old .. "-wal"
	return common.retention.prune()
end)
check(result == 0 and common.file_exists(old) and calls.closes == 2,
	"a failed fallback sidecar seek closes the handle and leaves the recording untouched")
clear()
old = fixture("fallback-age-20260101T000000Z")
common.settings:set("recorder.retention_age", "1d")
calls, result = trace_prune(function()
	core.statx = nil
	return common.retention.prune(1767268800)
end)
check(result == 0 and calls.reads == 1 and calls.seeks == 0 and #calls.stats == 0
	and not calls.opens[old .. "-wal"] and not calls.opens[old .. "-shm"],
	"age-only cleanup still skips sidecar access without statx")
clear()
print(checks .. " checks passed")
