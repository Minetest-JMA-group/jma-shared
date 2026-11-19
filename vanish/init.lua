local hud_ids = {}
local old_immortal = {}

vanish = {}
vanish.vanished = {}

local has_mcl_potions = core.global_exists("mcl_potions")

function vanish.on(player)
	local player_name = player:get_player_name()

	if vanish.vanished[player_name] or not core.get_player_by_name(player_name) then
		return
	end

	vanish.vanished[player_name] = true
	local armor_groups = player:get_armor_groups()
	old_immortal[player_name] = armor_groups.immortal

	player:override_day_night_ratio(1)
	player:set_observers({})
	player:set_hp(5000)

	armor_groups.immortal = 1
	player:set_armor_groups(armor_groups)

	if has_mcl_potions then
		mcl_potions.give_effect("invisibility", player, nil, "INF", true, true)
	end

	core.chat_send_player(player_name, core.colorize("red", "Note: You are currently in Vanish mode."))

	hud_ids[player_name] = player:hud_add({
		type = "text",
		position = {x = 0.5, y = 0.5},
		offset = {x = 0, y = 30},
		text = "You are vanished",
		number = 0xFF00FF,
		style = 3,
	})
end

function vanish.off(player)
	local player_name = player:get_player_name()

	if not vanish.vanished[player_name] or not core.get_player_by_name(player_name) then
		return
	end

	player:override_day_night_ratio()
	player:set_observers(nil)

	if has_mcl_potions then
		mcl_potions.clear_effect(player, "invisibility")
	end

	-- CTF can change fleshy when spawn immunity expires while vanished.
	-- Restore only the group owned by vanish, preserving the game's current armor.
	local armor_groups = player:get_armor_groups()
	armor_groups.immortal = old_immortal[player_name]
	player:set_armor_groups(armor_groups)

	if hud_ids[player_name] then
		player:hud_remove(hud_ids[player_name])
		hud_ids[player_name] = nil
	end

	vanish.vanished[player_name] = nil
	old_immortal[player_name] = nil
end

core.register_privilege("vanish", "Allows to make players invisible")

core.register_on_leaveplayer(function(player)
	local player_name = player:get_player_name()
	vanish.vanished[player_name] = nil
	old_immortal[player_name] = nil
	hud_ids[player_name] = nil
end)

core.register_chatcommand("vanish", {
	params = "[player]",
	description = "Make yourself or another player invisible",
	privs = {vanish = true},
	func = function(player_name, param)
		local target_name = (param or ""):match("^%s*(.-)%s*$")
		if target_name == "" then target_name = player_name end
		local player = core.get_player_by_name(target_name)

		if not player then
			return false, "Player is not online."
		end

		if vanish.vanished[target_name] then
			return false, target_name == player_name
				and "You are already vanished. Use /unvanish first."
				or target_name .. " is already vanished."
		end

		vanish.on(player)
		return true, target_name == player_name
			and "You are now vanished." or target_name .. " is now vanished."
	end
})

core.register_chatcommand("unvanish", {
	params = "[player]",
	description = "Make yourself or another player visible again",
	privs = {vanish = true},
	func = function(player_name, param)
		local target_name = (param or ""):match("^%s*(.-)%s*$")
		if target_name == "" then target_name = player_name end
		local player = core.get_player_by_name(target_name)

		if not player then
			return false, "Player is not online."
		end

		if not vanish.vanished[target_name] then
			return false, target_name == player_name
				and "You are not vanished." or target_name .. " is not vanished."
		end

		vanish.off(player)
		if target_name ~= player_name then
			core.chat_send_player(target_name, "You are now visible.")
		end
		return true, target_name == player_name
			and "You are now visible." or target_name .. " is now visible."
	end
})

core.register_chatcommand("vanished", {
	description = "Show list of vanished players",
	privs = {vanish = true},
	func = function()
		local out = {}

		for player_name in pairs(vanish.vanished) do
			table.insert(out, player_name)
		end

		table.sort(out)

		return true, "Vanished: " .. table.concat(out, ", ")
	end
})
