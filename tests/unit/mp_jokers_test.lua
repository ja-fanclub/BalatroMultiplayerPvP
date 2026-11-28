-- Pizza, Penny Pincher and Taxes between two players (tests/support/fx_pair.lua), including
-- lost messages, reconnects and a crash.
-- Run from the repo root: luajit tests/unit/mp_jokers_test.lua
local Pair = dofile("tests/support/fx_pair.lua")
local check = Pair.check

local function new_pair()
	local pair = Pair.new()
	for _, name in ipairs({ "pizza", "penny_pincher", "taxes" }) do
		pair:load("objects/jokers/" .. name .. ".lua")
	end
	return pair, pair.alice, pair.bob
end

-- Pizza: alice eats it at the end of ante 2's PvP. +2 for her, +1 for bob, for ante 3 only.
local function eat_pizza(alice)
	local pizza = alice:hold("j_mp_pizza")
	alice:round(2, "Boss")
	alice:calculate(pizza, { mp_end_of_pvp = true })
end

do
	local pair, alice, bob = new_pair()
	bob:round(2, "Boss")
	eat_pizza(alice)
	pair:deliver()
	check("pizza: alice +2 in ante 3", alice:round(3, "Small"):discards(), 5)
	check("pizza: bob +1 in ante 3 Small", bob:round(3, "Small"):discards(), 4)
	check("pizza: bob +1 in ante 3 Boss", bob:round(3, "Boss"):discards(), 4)
	check("pizza: alice back in ante 4", alice:round(4, "Small"):discards(), 3)
	check("pizza: bob back in ante 4", bob:round(4, "Small"):discards(), 3)
end

do -- shown when it starts and ends, like 0.5.5: the "+n" pop, not just a new round's count
	local pair, alice, bob = new_pair()
	alice:round(2, "Boss")
	bob:round(2, "Boss")
	alice:ante_up() -- the PvP is over: alice is in ante 3 when Pizza is eaten
	local before = alice:discards()
	alice:calculate(alice:hold("j_mp_pizza"), { mp_end_of_pvp = true })
	check("pizza shown: alice +2 at once", alice:discards(), before + 2)
	pair:deliver()
	check("pizza shown: bob not yet (still ante 2)", bob:discards(), 3)
	check("pizza shown: bob +1 at his ante-up", bob:ante_up():discards(), 4)
	check("pizza shown: still +1 at his next round", bob:round(3, "Small"):discards(), 4)
	bob:round(3, "Boss")
	check("pizza shown: -1 at the ante-up that ends it", bob:ante_up():discards(), 3)
end

do -- bob was offline when it was sent: his reconnect reads alice's log
	local pair, alice, bob = new_pair()
	eat_pizza(alice)
	pair:deliver({ drop = true })
	check("pizza, bob offline: nothing yet", bob:round(3, "Small"):discards(), 3)
	bob:reconnect()
	check("pizza, bob offline: +1 from the next round", bob:round(3, "Big"):discards(), 4)
end

do -- alice was offline when she sent it: her reconnect sends it again
	local pair, alice, bob = new_pair()
	eat_pizza(alice)
	pair:deliver({ drop = true })
	alice:reconnect()
	check("pizza, alice offline: bob +1", bob:round(3, "Small"):discards(), 4)
end

do -- bob crashes after the gift: back to his save, his own log, then alice's log. Once.
	local pair, alice, bob = new_pair()
	bob:round(2, "Boss")
	local save = bob:save()
	eat_pizza(alice)
	pair:deliver()
	bob:crash(save)
	check("pizza, bob crashed: his own log alone brings it back", bob:round(3, "Small"):discards(), 4)
	bob:reconnect()
	alice:reconnect()
	check("pizza, bob crashed: still +1 once after catching up", bob:round(3, "Big"):discards(), 4)
end

-- Penny Pincher: pays $1 per $3 of the opponent's shop after the same blind, one ante back.
do
	local pair, alice, bob = new_pair()
	local pincher = bob:hold("j_mp_penny_pincher")
	alice:round(1, "Small")
	alice:leaves_shop(9)
	alice:round(1, "Big")
	alice:leaves_shop(6)
	pair:deliver()
	check("pincher: nothing in ante 1", bob:round(1, "Small"):dollar_bonus(pincher), 0)
	check("pincher: ante 2 Small reads her ante 1 Small shop", bob:round(2, "Small"):dollar_bonus(pincher), 3)
	check("pincher: ante 2 Big reads her ante 1 Big shop", bob:round(2, "Big"):dollar_bonus(pincher), 2)
	check("pincher: her Boss shop was never reported", bob:round(2, "Boss"):dollar_bonus(pincher), 0)
end

do -- the shop report was lost: bob's reconnect reads it from her log
	local pair, alice, bob = new_pair()
	local pincher = bob:hold("j_mp_penny_pincher")
	alice:round(1, "Small")
	alice:leaves_shop(12)
	pair:deliver({ drop = true })
	bob:reconnect()
	check("pincher, report lost: paid after reconnect", bob:round(2, "Small"):dollar_bonus(pincher), 4)
end

-- Taxes: +4 Mult per card the opponent sold since their last PvP blind, added when bob selects
-- the PvP blind. PvP starts in ante 2, so ante 2 counts every sell since the game began.
local function select_pvp(bob, taxes, ante)
	bob:round(ante, "Boss")
	bob:calculate(taxes, { cardarea = bob.G.jokers, setting_blind = true, blind = { key = "bl_mp_nemesis" } })
	return taxes.ability.extra.mult
end

do
	local pair, alice, bob = new_pair()
	local taxes = bob:hold("j_mp_taxes")
	alice:sells(1) -- before her first blind
	alice:round(1, "Small")
	alice:sells(1)
	alice:round(2, "Big")
	alice:sells(1)
	pair:deliver()
	check("taxes: ante 2 counts all 3 sells so far", select_pvp(bob, taxes, 2), 12)
	alice:round(2, "Boss")
	alice:sells(2) -- after her ante 2 PvP
	alice:round(3, "Small")
	alice:sells(1)
	pair:deliver()
	check("taxes: ante 3 adds the 3 sells since her last PvP", select_pvp(bob, taxes, 3), 24)
	check("taxes: a PvP with no new sells adds nothing", select_pvp(bob, taxes, 4), 24)
end

do -- sells while bob was offline still count
	local pair, alice, bob = new_pair()
	local taxes = bob:hold("j_mp_taxes")
	alice:round(1, "Small")
	alice:sells(2)
	pair:deliver({ drop = true })
	bob:reconnect()
	check("taxes, sells lost: counted after reconnect", select_pvp(bob, taxes, 2), 8)
end

Pair.finish("mp_jokers_test")
