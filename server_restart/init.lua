-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (c) 2024 Nanowolf4 (n4w@tutanota.com)

server_restart = {}
local ie = core.request_insecure_environment()
if not ie then
	core.log("action", "[server_restart]: Insecure environment is not available, server restart will not work.")
	return
end

local shell_command = core.settings:get("restart_command")
local update_command = core.settings:get("update_command")
local disconnect_msg = "Server is restarting. Please reconnect in a couple seconds."

local do_restart = function()
	for _, p in ipairs(core.get_connected_players()) do
		core.disconnect_player(p:get_player_name(), disconnect_msg, true)
	end
	ie.os.execute(shell_command)
	core.after(2, core.request_shutdown, disconnect_msg, true)
end


if not shell_command then
	do_restart = function()
		core.request_shutdown(disconnect_msg, true)
	end
end

local formspec = "formspec_version[7]"
	.. "size[12,3]"
	.. "no_prepend[]"
	.. "hypertext[0,0;12,3;hypertext;<global valign=middle><center><b>%s</b>\n%s</center>]"

if core.global_exists("server_shield") then
	server_shield.log.register_template("server_restart_notice", {
		detailed_text = "[server_restart]: Server restart scheduled by **%s**\n" ..
			"Reason: %s\n" ..
			"Countdown: %s\n" ..
			"Players online: %d\n" ..
			"Target player count: %s\n" ..
			"Server uptime: %s",
		args = function(ctx)
			return {
				ctx.requested_by,
				ctx.reason,
				ctx.countdown,
				ctx.players_online,
				ctx.target_players,
				ctx.uptime,
			}
		end,
		target = {"discord", "xmpp", "log"},
		discord_channel = "alert_admin",
		include_extra = false,
		cooldown = 0,
	})

	server_shield.log.register_template("server_started", {
		detailed_text = "[server_restart]: Server started.",
		target = {"discord", "xmpp", "log"},
		discord_channel = "alert_admin",
		include_extra = false,
		cooldown = 0,
	})

	core.register_on_mods_loaded(function()
		server_shield.log.send("server_started", {})
	end)
end

local function notify_restart(requested_by, reason, delay, target_players)
	if not core.global_exists("server_shield") then
		return
	end

	server_shield.log.send("server_restart_notice", {
		player = requested_by,
		requested_by = requested_by or "unknown",
		reason = reason or "unknown",
		countdown = algorithms.time_to_string(delay or 0),
		players_online = #core.get_connected_players(),
		target_players = target_players and target_players or "unlimited",
		uptime = algorithms.time_to_string(core.get_server_uptime()),
	})
end

function server_restart.request_restart(playername, time, reason, target_players)
    local requestedby_msg = "Restart requested by " .. playername
    core.log("action", "[server_restart]: " .. requestedby_msg)

	notify_restart(playername, reason, time, target_players)

	if time == 0 then
		do_restart()
		return
	end

	core.after(time, function()
		local msg = "The server will be restarted, and it should only take a moment. Please reconnect afterward."
		core.chat_send_all(core.colorize("red", "- " .. msg .. "\n" .. requestedby_msg))
		for _, p in ipairs(core.get_connected_players()) do
			core.show_formspec(p:get_player_name(), "server_restart", string.format(formspec, msg, requestedby_msg))
		end
		core.after(8, do_restart)
	end)
end

core.register_chatcommand("restart", {
	params = "<time>",
	description = "Request a server restart",
	privs = {dev = true},
	func = function(name, param)
		local time = tonumber(param) or 0
		server_restart.request_restart(name, time, "manual (/restart)")
		return true, "Ok"
	end
})

function server_restart.update()
	if not update_command then return false end
	local ret = ie.os.execute(update_command)
	return ret
end

core.register_chatcommand("update", {
	description = "Run the server update service without restarting",
	privs = { dev = true },
	func = function(name, param)
		if not update_command then
			return false, "Update command is not set. Not doing anything."
		end
		if not ie.os.execute(update_command) then
			return false, "Update failed. Check logs for details."
		end
		return true, "Update successful"
	end
})

local restart_max_players
local requested_by

if not core.global_exists("ctf_modebase") then
	core.register_chatcommand("qrestart", {
		params = "[players]",
		description = "Request a server restart",
		privs = {dev = true},
		func = function(name, param)
			requested_by = name

			local players = tonumber(param)
			if players then
				restart_max_players = players
			end

			if not players then
				return false, "Please provide a player count"
			else
				core.log("[server_restart]: Restart queued by "..name.." when there are <="..players.." players online")
				return true, "Ok. The server will be restarted when there are <="..players.." players online."
			end
		end
	})

	core.register_chatcommand("qcancel", {
		description = "Cancel scheduled server restart",
		privs = {dev = true},
		func = function(name)
			if restart_max_players then
				restart_max_players = nil
				core.log("[server_restart]: Restart cancelled by "..name)
				return true, "Cancelled."
			end
			return false, "Nothing to cancel"
		end
	})

	core.register_on_leaveplayer(function(ObjectRef, timed_out)
		if restart_max_players then
			local players = core.get_connected_players()
			if restart_max_players >= #players then
				server_restart.request_restart(requested_by, 3,
					"queued /qrestart: players online <= " .. restart_max_players, restart_max_players)
			end
		end
	end)

	return
end

core.register_chatcommand("qrestart", {
	params = "[players]",
	description = "Request a server restart after the match",
	privs = {dev = true},
	func = function(name, param)
		requested_by = name
		ctf_modebase.restart_on_next_match = true

		local players = tonumber(param)
		if players then
			restart_max_players = players
			ctf_modebase.restart_on_next_match = false
		end

		if not players then
			core.log("[server_restart]: Restart queued by "..name.." after match end")
			return true, "Ok. The server will be restarted after the match."
		else
			core.log("[server_restart]: Restart queued by "..name.." when there are <="..players.." players online")
			return true, "Ok. The server will be restarted when there are <="..players.." players online."
		end
	end
})

core.register_chatcommand("qcancel", {
	description = "Cancel scheduled server restart",
	privs = {dev = true},
	func = function(name)
		if ctf_modebase.restart_on_next_match then
			requested_by = nil
			ctf_modebase.restart_on_next_match = false
			restart_max_players = nil
			core.log("[server_restart]: Restart cancelled by "..name)
			return true, "Cancelled."
		end
		return false, "Nothing to cancel"
	end
})

ctf_api.register_on_match_end(function()
	if ctf_modebase.restart_on_next_match then
		server_restart.request_restart(requested_by, 3,
			"queued /qrestart: restart after match end")
	end

	if restart_max_players then
		local players = core.get_connected_players()
		if restart_max_players >= #players then
			server_restart.request_restart(requested_by, 3,
				"queued /qrestart: players online <= " .. restart_max_players, restart_max_players)
		else
			core.log("[server_restart]: Not restarting yet")
		end
	end
end)

core.register_on_leaveplayer(function(ObjectRef, timed_out)
	if restart_max_players then
		local players = core.get_connected_players()
		if restart_max_players <= 0 and #players <= 0 then
			server_restart.request_restart(requested_by, 3,
				"queued /qrestart: no players online")
		end
	end
end)