-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (c) 2026 Marko Petrović

relays = {}

local is_xmpp = core.global_exists("xmpp_relay")
local is_discord = core.global_exists("discord") and discord.enabled
local xmpp_action_log = "aclog@conference.jmaminetest.mooo.com"
local xmpp_report_log = "reportlog@conference.jmaminetest.mooo.com"
local xmpp_feedback_log = "feedbacklog@conference.jmaminetest.mooo.com"

-- Each send_* function returns true when at least one backend accepted the
-- message. Delivery is asynchronous, so true does not guarantee that the
-- message reached the XMPP room or Discord channel.
relays.send_action_report = function(message, ...)
	local final_msg = string.format(message, ...)
	local sent = false
	if is_xmpp then
		xmpp_relay.send(final_msg, xmpp_action_log)
		sent = true
	end
	if is_discord then
		discord.send_action_report("%s", final_msg)
		sent = true
	end
	return sent
end

relays.send_report = function(message, ...)
	local final_msg = string.format(message, ...)
	local sent = false
	if is_xmpp then
		xmpp_relay.send(final_msg, xmpp_report_log)
		sent = true
	end
	if is_discord then
		discord.send_report("%s", final_msg)
		sent = true
	end
	return sent
end

relays.send_feedback = function(message, ...)
	local final_msg = string.format(message, ...)
	local sent = false
	if is_xmpp then
		xmpp_relay.send(final_msg, xmpp_feedback_log)
		sent = true
	end
	if is_discord then
		discord.send_feedback("%s", final_msg)
		sent = true
	end
	return sent
end
