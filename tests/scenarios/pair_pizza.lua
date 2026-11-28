-- Pizza on two real clients. The guest holds Pizza and plays one card a hand, so it ends ante 2's
-- PvP blind with the lower score; the host starts a few seconds late and plays five, so it still
-- has hands left (and is often mid-hand) when the PvP ends. That is when the host's +1 used to be
-- lost to its own ante-up.
--   Ante 3: the guest has +2 discards, the host +1.
--   Ante 4: both are back to their base.
-- The host logs how the +1 arrived ("hold" = it came while the host was still in ante 2).
-- Run with bash scripts/run_pair.sh pair_pizza.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local base, arrival

local function give(key)
	G.GAME.banned_keys[key] = nil -- create_card rolls another joker for a banned key
	return SMODS.add_card({ set = "Joker", key = key })
end

local function state_name()
	for name, value in pairs(G.STATES) do
		if value == G.STATE then return name end
	end
	return tostring(G.STATE)
end

local function discards_are(extra, label)
	return {
		run = function(S)
			local want = base + extra
			local got = G.GAME.round_resets.discards
			S.check(got == want, ("%s %s discards %s, want %s"):format(P.role, label, tostring(got), want))
			S.check(next(PVP.GAME.pizza_pending) == nil, P.role .. " " .. label .. " has no Pizza discard waiting")
		end,
	}
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.jump_to_pvp(2),
	{
		run = function()
			base = G.GAME.round_resets.discards
		end,
	},
	P.only("guest", {
		run = function()
			give("j_mp_pizza")
		end,
	}),
	P.only("host", {
		run = function()
			local receive = PVP.PIZZA.receive
			PVP.PIZZA.receive = function(amount, ante)
				local mine = PVP.PIZZA.my_ante()
				arrival = ante and PVP.PIZZA.rule(ante, mine) or "no ante"
				P.note(("Pizza +%s for ante %s arrived in ante %s, state %s: %s"):format(
					tostring(amount), tostring(ante), tostring(mine), state_name(), arrival
				))
				return receive(amount, ante)
			end
		end,
	}),
	P.play_pvp_blind(P.only("host", { wait = 3 })),
	P.sync("pvp_2_done", 180),
	P.next_round(),
	P.only("host", {
		run = function(S)
			S.check(arrival ~= nil, "host got the Pizza message (" .. tostring(arrival) .. ")")
		end,
	}),
	P.only("guest", discards_are(2, "ante 3")),
	P.only("host", discards_are(1, "ante 3")),
	P.sync("ante_3", 60),
	P.jump_to_pvp(3),
	P.play_pvp_blind(),
	P.sync("pvp_3_done", 180),
	P.next_round(),
	discards_are(0, "ante 4"),
	P.sync("ante_4", 60),
	P.snapshot("after_pizza")
)
