-- Run from the repository root: luajit vanish/tests/test_vanish.lua
local commands = {}
local leave
local player = {name = "tester"}
local function copy(t)
	local result = {}
	for k, v in pairs(t) do result[k] = v end
	return result
end
function player:get_player_name() return self.name end
function player:get_armor_groups() return copy(self.armor) end
function player:set_armor_groups(groups) self.armor = copy(groups) end
function player:override_day_night_ratio() end
function player:set_observers() end
function player:set_hp() end
function player:hud_add() return 1 end
function player:hud_remove() end
core = {
	global_exists = function() return false end,
	get_player_by_name = function(name) return name == player.name and player or nil end,
	chat_send_player = function() end,
	colorize = function(_, text) return text end,
	register_privilege = function() end,
	register_on_leaveplayer = function(callback) leave = callback end,
	register_chatcommand = function(name, command) commands[name] = command end,
}
table.copy = copy

dofile(arg[1] or "vanish/init.lua")

local function command(name)
	local ok, message = commands[name].func(player.name)
	assert(ok, message)
end

-- CTF's give_immunity and remove_immunity replace the armor groups.
player.armor = {fleshy = 0}
command("vanish")
player:set_armor_groups({fleshy = 100})
command("unvanish")
assert(player.armor.fleshy == 100, "unvanish resurrected expired spawn immunity")
assert(not player.armor.immortal or player.armor.immortal == 0)

-- Immunity granted during vanish must remain active when it ends.
player.armor = {fleshy = 100}
command("vanish")
player:set_armor_groups({fleshy = 0})
command("unvanish")
assert(player.armor.fleshy == 0, "unvanish removed active spawn immunity")

-- Preserve armor changes and pre-existing immortality; repeated API calls
-- must not replace the original value with vanish's own immortal = 1.
for _, immortal in ipairs({0, 2, false}) do
	player.armor = {fleshy = 75, immortal = immortal or nil}
	vanish.on(player)
	assert(player.armor.immortal == 1)
	vanish.on(player)
	player.armor.fleshy = 50
	player.armor.fire = 25
	vanish.off(player)
	assert(player.armor.immortal == (immortal or nil))
	assert(player.armor.fleshy == 50 and player.armor.fire == 25)
	vanish.off(player)
	assert(player.armor.fleshy == 50)
end

player.armor = {fleshy = 100, immortal = 2}
vanish.on(player)
leave(player)
assert(not vanish.vanished[player.name])
player.armor = {fleshy = 100}
command("vanish")
command("unvanish")
assert(player.armor.immortal == nil, "previous session's immortality leaked")
print("vanish regression tests passed")
