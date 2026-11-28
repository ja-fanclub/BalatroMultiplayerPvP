-- The opponent's sells since their last PvP blind: last ante's Boss shop plus this ante's Small
-- and Big. Before PvP starts, every sell so far (ante 0's Boss means before their first blind).
local function next_taxes_total_mult_gain(card)
	local ante = G.GAME.round_resets.ante
	local first = ante <= PVP.LOBBY.config.pvp_start_round and 0 or ante - 1
	local sells = 0
	for a = first, ante do
		for _, blind in ipairs({ "Small", "Big", "Boss" }) do
			if (a > first or blind == "Boss") and not (a == ante and blind == "Boss") then
				sells = sells + PVP.FX.opponent_fact("sold", a, blind)
			end
		end
	end
	return sells * card.ability.extra.mult_gain
end

SMODS.Atlas({
	key = "taxes",
	path = "j_taxes.png",
	px = 71,
	py = 95,
})

MPAPI.Joker({
	key = "taxes",
	atlas = "taxes",
	rarity = 1,
	cost = 5,
	unlocked = true,
	discovered = true,
	blueprint_compat = true,
	eternal_compat = true,
	perishable_compat = false,
	config = { extra = { mult_gain = 4, mult = 0 } },
	loc_vars = function(self, info_queue, card)
		PVP.UTILS.add_nemesis_info(info_queue)
		return { vars = { card.ability.extra.mult_gain, card.ability.extra.mult } }
	end,
	calculate = function(self, card, context)
		if context.cardarea == G.jokers and context.joker_main then
			return {
				mult = card.ability.extra.mult,
			}
		elseif
			context.cardarea == G.jokers
			and context.setting_blind
			and not context.blueprint
			and context.blind.key == "bl_mp_nemesis"
		then
			card.ability.extra.mult = card.ability.extra.mult + next_taxes_total_mult_gain(card)
			return {
				message = localize("k_filed_ex"),
			}
		end
	end,
	mp_credits = {
		idea = { "Zwei" },
		art = { "DottyKitty" },
		code = { "Virtualized" },
	},
})
