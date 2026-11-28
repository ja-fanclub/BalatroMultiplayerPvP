SMODS.Atlas({
	key = "pizza",
	path = "j_pizza.png",
	px = 71,
	py = 95,
})

MPAPI.Joker({
	key = "pizza",
	atlas = "pizza",
	rarity = 1,
	cost = 4,
	unlocked = true,
	discovered = true,
	blueprint_compat = false,
	eternal_compat = false,
	perishable_compat = true,
	config = { extra = { discards = 2, discards_nemesis = 1 } },
	-- Shows a display-only copy on the opponent's board (framework wires add/remove_from_deck).
	phantom = true,
	loc_vars = function(self, info_queue, card)
		PVP.UTILS.add_nemesis_info(info_queue)
		return { vars = { card.ability.extra.discards, card.ability.extra.discards_nemesis } }
	end,
	calculate = function(self, card, context)
		if context.mp_end_of_pvp and not context.blueprint and not PVP.is_phantom(card) then
			-- Both count for the ante after this PvP (lib/opponent_fx.lua).
			local window = { ante = PVP.FX.position().ante + 1 }
			PVP.FX.give("self", "discards", card.ability.extra.discards, window)
			PVP.FX.give("opponent", "discards", card.ability.extra.discards_nemesis, window)
			card:remove_from_deck()
			card:start_dissolve({ G.C.RED }, nil, 1.6)
			return {
				message = localize("k_eaten_ex"),
				colour = G.C.RED,
			}
		end
	end,
	mp_credits = {
		idea = { "Virtualized" },
		art = { "TheTrueRaven" },
		code = { "Virtualized" },
	},
})
