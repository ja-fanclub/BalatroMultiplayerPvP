-- Pizza, Taxes and Penny Pincher on two real clients. The host holds Pizza and the guest holds
-- Taxes and Penny Pincher. They play ante 2's PvP (Pizza gets eaten), the host spends $6 and
-- sells a card in the shop after it, then they play ante 3's PvP.
--   Pizza: in ante 3 the host has +2 discards and the guest +1.
--   Taxes: the guest gains +4 Mult at ante 3's PvP for the host's one sell.
--   Penny Pincher: at the end of ante 3's PvP it pays $2 for the host's $6 shop.
-- Run with bash scripts/run_pair.sh pair_mp_jokers. BMP_DISCONNECT=<seconds> also knocks one
-- player offline at a random moment (P.random_disconnect).
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local base, taxes, pincher

local function give(key)
	G.GAME.banned_keys[key] = nil -- create_card rolls another joker for a banned key
	return SMODS.add_card({ set = "Joker", key = key })
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS),
	P.sync("in_lobby"),
	P.random_disconnect(),
	P.start(),
	P.reach_blind_select(),
	P.jump_to_pvp(2),
	{
		run = function()
			base = G.GAME.round_resets.discards
		end,
	},
	P.only("host", {
		run = function()
			give("j_mp_pizza")
		end,
	}),
	P.only("guest", {
		run = function()
			taxes, pincher = give("j_mp_taxes"), give("j_mp_penny_pincher")
		end,
	}),
	P.play_pvp_blind(),
	P.sync("pvp_2_done", 180),
	P.next_round(function()
		return G.STATE == G.STATES.SHOP
	end),
	P.only("host", {
		wait = 2, -- let the shop open
		run = function()
			ease_dollars(-6) -- what buying something costs; counted as shop spend
			give("j_joker"):sell_card()
		end,
	}),
	P.next_round(),
	{
		run = function(S)
			local want = base + (P.role == "host" and 2 or 1)
			S.check(
				G.GAME.round_resets.discards == want,
				("%s ante 3 discards %s, want %s"):format(P.role, tostring(G.GAME.round_resets.discards), want)
			)
		end,
	},
	P.sync("ante_3", 60),
	P.jump_to_pvp(3),
	P.play_pvp_blind(),
	P.only("guest", {
		run = function(S)
			local mult = taxes.ability.extra.mult
			S.check(mult == 4, "guest Taxes mult " .. tostring(mult) .. ", want 4")
			local paid = pincher.config.center:calc_dollar_bonus(pincher) or 0
			S.check(paid == 2, "guest Penny Pincher pays $" .. tostring(paid) .. ", want $2")
		end,
	}),
	P.sync("pvp_3_done", 180),
	P.snapshot("after_mp_jokers")
)
