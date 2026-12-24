-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (c) 2025 Farooq Karimi Zadeh
-- Copyright (c) 2026 Marko Petrović

local modname = core.get_current_modname()
local S = core.get_translator(modname)

local FORMNAME = modname .. ":form"

local FEEDBACK_MAX_LENGTH = 10000
local ONE_HOUR = 3600 -- in seconds
local MAX_FEEDBACKS_PER_HOUR = 4

local feedbacks_path = core.settings:get("feedback_path")
local min_playtime = tonumber(core.settings:get("feedback_min_playtime")) or 0

-- Players may send up to MAX_FEEDBACKS_PER_HOUR feedbacks within a rolling
-- one hour window. A new window starts once the first message is more than an
-- hour old. The state is in memory only, so a server restart clears it.
--- @type { [PlayerName]: number }
local window_start_times = {}

-- How many feedbacks the player already sent in the current window.
--- @type { [PlayerName]: number }
local feedback_counts = {}

--- @param pname PlayerName
--- @return boolean, ("muted" | "playtime" | "ratelimit")?
local function can_send_feedback(pname)
	if simplemod.is_muted(pname) then
		return false, "muted"
	end
	if playtime.get_total_playtime(pname) < min_playtime then
		core.debug("Not enough playtime for " .. pname .. " to send feedback")
		return false, "playtime"
	end

	local started = window_start_times[pname]
	if started == nil or os.time() - started > ONE_HOUR then
		feedback_counts[pname] = nil
		return true
	end
	if (feedback_counts[pname] or 0) >= MAX_FEEDBACKS_PER_HOUR then
		return false, "ratelimit"
	end
	return true
end

-- The insecure environment is only used to append to the configured feedback
-- directory. Without it (the mod is not in secure.trusted_mods) feedback is
-- still relayed to the admins, it is just not saved to disk.
local insecure_env = core.request_insecure_environment()
local io = insecure_env and insecure_env.io

if not io then
	core.log("warning", "[" .. modname
		.. "] not in secure.trusted_mods; feedback will not be saved to disk")
elseif type(feedbacks_path) ~= "string" or feedbacks_path == "" then
	core.log("warning", "[" .. modname
		.. "] feedback_path is not set; feedback will not be saved to disk")
end

--- @param pname PlayerName
--- @param feedback string
--- @return boolean, ("length" | "muted" | "playtime" | "ratelimit" | "server")?
local function record_feedback(pname, feedback)
	local can_send, reason = can_send_feedback(pname)
	if not can_send then
		return false, reason
	end
	if string.len(feedback) > FEEDBACK_MAX_LENGTH then
		return false, "length"
	end

	local saved = false
	if io and type(feedbacks_path) == "string" and feedbacks_path ~= "" then
		local this_feedback_path = feedbacks_path .. "/" .. pname .. ".txt"
		local file, err = io.open(this_feedback_path, "a")
		if file then
			-- The file methods return nil plus an error instead of throwing, so
			-- the return values have to be checked to know whether the write
			-- really happened. close() also reports deferred flush errors.
			local write_ok, write_err = file:write("\n\n", feedback)
			local close_ok, close_err = file:close()
			if write_ok ~= nil and close_ok ~= nil then
				saved = true
			else
				core.log("warning", "[" .. modname .. "] could not write to '"
					.. this_feedback_path .. "': "
					.. tostring(write_err or close_err))
			end
		else
			core.log("warning", "[" .. modname .. "] could not open '"
				.. this_feedback_path .. "': " .. tostring(err))
		end
	end

	local relayed = relays.send_feedback("Feedback: **%s**: %s", pname, feedback)
	if not saved and not relayed then
		return false, "server"
	end

	local now = os.time()
	local started = window_start_times[pname]
	if started == nil or now - started > ONE_HOUR then
		window_start_times[pname] = now
		feedback_counts[pname] = 1
	else
		feedback_counts[pname] = (feedback_counts[pname] or 0) + 1
	end

	return true
end

--- @param reason ("length" | "muted" | "playtime" | "ratelimit" | "server")?
--- @return string
local function feedback_error_message(reason)
	if reason == "muted" then
		return S("You are currently muted and cannot submit feedback.")
	elseif reason == "playtime" then
		return S("You don't have enough playtime to send feedback")
	elseif reason == "ratelimit" then
		return S("You can send at most @1 feedbacks per hour",
			tostring(MAX_FEEDBACKS_PER_HOUR))
	elseif reason == "length" then
		return S("Your feedback is too long. Maximum length is @1",
			tostring(FEEDBACK_MAX_LENGTH))
	end
	return S("Your feedback could not be recorded")
end

core.register_chatcommand("feedback", {
	params = S("[Your feedback]"),
	description = S("Send the server admins feedback about the game."),
	func = function(pname, params)
		if simplemod.is_muted(pname) then
			return false, S("You are currently muted and cannot submit feedback.")
		end

		if params ~= "" then
			local ok, reason = record_feedback(pname, params)
			if ok then
				return true, S("Thanks! Your feedback has been recorded!")
			end
			return true, feedback_error_message(reason)
		end

		core.show_formspec(
			pname,
			FORMNAME,
			"formspec_version[4]size[6.6,8]"
			.. "box[0,0;6.6,8;#000000BB]"
			.. "textarea[0.2,0.6;6,6;feedback;Feedback;]"
			.. "button_exit[1,6.9;2,0.8;quit;Cancel]"
			.. "button[3.4,6.9;2,0.8;submit;Submit]"
		)
		return true
	end,
})

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= FORMNAME then
		return
	end
	if not fields.submit then
		return
	end

	local pname = player:get_player_name()
	local feedback = fields.feedback or ""
	if feedback:trim() == "" then
		core.chat_send_player(pname, S("Please enter some feedback."))
		return true
	end

	local ok, reason = record_feedback(pname, feedback)
	if ok then
		core.close_formspec(pname, formname)
		core.chat_send_player(pname, S("Thanks! Your feedback has been recorded!"))
		return true
	end

	core.chat_send_player(pname, feedback_error_message(reason))
	-- Keep the form open when the text is too long so it can be shortened.
	if reason ~= "length" then
		core.close_formspec(pname, formname)
	end
	return true
end)
