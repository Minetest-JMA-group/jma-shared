playtime = {}

local current = {}
local total = {}

local storage = core.get_mod_storage()

function playtime.load_playtime(name)
	return storage:get_int("playtime:" .. name)
end

function playtime.get_current_playtime(name)
	if not current[name] then
		return 0
	end
	return os.time() - current[name]
end

-- Function to get playtime
function playtime.get_total_playtime(name)
	if not core.get_player_by_name(name) or not total[name] then
		return playtime.load_playtime(name)
	end

	return total[name] + playtime.get_current_playtime(name)
end

function playtime.remove_playtime(name)
	storage:set_string(name, "")
	storage:set_int("last_leave:" .. name, 0)
end

local function save_playtime(player)
	local name = player:get_player_name()
	if total[name] then
		storage:set_int("playtime:" .. name, total[name] + playtime.get_current_playtime(name))
	end

	storage:set_string("last_leave:" .. name, os.time())
	current[name] = nil
	total[name] = nil
end

function playtime.get_last_leave(name)
	return tonumber(storage:get_string("last_leave:" .. name)) or 0
end

core.register_on_leaveplayer(function(player)
	save_playtime(player)
end)

core.register_on_shutdown(function(player)
	for _, p in ipairs(core.get_connected_players()) do
		save_playtime(p)
	end
end)

core.register_on_joinplayer(function(player)
	local name = player:get_player_name()
	current[name] = os.time()
	total[name] = playtime.load_playtime(name)
end)

function playtime.seconds_to_clock(seconds)
	local seconds = tonumber(seconds)

	if seconds <= 0 then
		return "00:00:00";
	else
		local hours = string.format("%02.f", math.floor(seconds/3600));
		local mins = string.format("%02.f", math.floor(seconds/60 - (hours*60)));
		local secs = string.format("%02.f", math.floor(seconds - hours*3600 - mins *60));
		return hours..":"..mins..":"..secs
	end
end

-- Registration time functions
core.register_on_newplayer(function(ObjectRef)
	local name = ObjectRef:get_player_name()
	storage:set_int("regtime:" .. name, os.time())
end)

function playtime.get_registration_time(name)
	local key = "regtime:" .. name
	if storage:contains(key) then
		return storage:get_int(key)
	end
	return 0
end

ccore.register_chatcommand("regtime", {
	description = "Get registration time",
	params = "[playername]",
	func = function(name, param)
		local target_name = param:trim()
		if target_name == "" then
			target_name = name
		elseif name ~= target_name and not core.check_player_privs(name, { server = true }) then
			return false,
			"You do not have permission to see other players' registration time"
		end

		if not core.player_exists(target_name) then
			return false, "Player does not exist"
		end

		local rtime = playtime.get_registration_time(target_name)
		if rtime == 0 then
			return false, "No registration time found"
		end

		return true, os.date("%Y-%m-%d %H:%M:%S", rtime)
	end
})

core.register_chatcommand("playtime", {
	params = "<playername>",
	description = "Shows total and current session playtime",
	func = function(name, param)
		local target_name = param:trim()
		if target_name == "" then
			target_name = name
		elseif name ~= target_name and not core.check_player_privs(name, { server = true }) then
			return false, "You do not have permission to see other players' playtime"
		end

		if not target_name then
			return false, "Invalid player name"
		end

		if not core.player_exists(target_name) then
			return false, "Player does not exist"
		end

		local ptime_total = playtime.get_total_playtime(target_name)
		if ptime_total == 0 then
			return false, "Player has no playtime"
		end

		local ptime_total_clock = playtime.seconds_to_clock(ptime_total)
		local ptime_current_clock = playtime.seconds_to_clock(playtime.get_current_playtime(target_name))

		return true, "Total playtime: " .. ptime_total_clock .. "\nCurrent playtime: " .. ptime_current_clock
	end,
})

core.register_chatcommand("transfer_playtime", {
    params = "<source> <destination>",
    description = "Transfer playtime from one player to another",
    privs = {server = true},
    func = function(name, param)
        local source_name, dest_name = param:match("^(%S+)%s+(%S+)$")

        if not source_name or not dest_name then
            return false, "Usage: /transfer_playtime <source> <destination>"
        end

        if not core.player_exists(source_name) or not core.player_exists(dest_name) then
            return false, "One or both players do not exist"
        end

        local time_to_transfer = playtime.get_total_playtime(source_name)

        if time_to_transfer <= 0 then
            return false, "Source player has no playtime to transfer"
        end

        local dest_total = playtime.get_total_playtime(dest_name)
        local new_total = dest_total + time_to_transfer

        storage:set_int("playtime:" .. dest_name, new_total)
        if total[dest_name] then
            total[dest_name] = new_total
            current[dest_name] = os.time()
        end

        storage:set_int("playtime:" .. source_name, 0)
        if total[source_name] then
            total[source_name] = 0
            current[source_name] = os.time()
        end

        core.log("action", "[playtime] " .. name .. " transferred " .. time_to_transfer ..
            "s from " .. source_name .. " to " .. dest_name)

        return true, "Transferred " .. playtime.seconds_to_clock(time_to_transfer) ..
            " from " .. source_name .. " to " .. dest_name .. "."
    end,
})
