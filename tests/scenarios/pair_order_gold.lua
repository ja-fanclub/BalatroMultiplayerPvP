-- The Order deck shuffle: each side turns a different card Gold with The Devil from an
-- Arcana pack, then both should draw their Gold card at about the same point next round.
-- Needs MPAPI with the one-line deck shuffle. Run with scripts/run_pair.sh pair_order_gold.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local target, drawn_at

local function find_button(node, name)
	if not node then return end
	if node.config and node.config.button == name then return node end
	for _, child in ipairs(node.children or {}) do
		local found = find_button(child, name)
		if found then return found end
	end
end

local function rebuild_blind_select()
	if G.blind_select then
		G.blind_select:remove()
		G.blind_select = nil
	end
	if G.blind_prompt_box then
		G.blind_prompt_box:remove()
		G.blind_prompt_box = nil
	end
	G.STATE_COMPLETE = false
end

local function name(card)
	return card.base.value .. " of " .. card.base.suit
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config) config.the_order = true end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),

	-- fixture: Small's tag is a Charm Tag, so skipping opens a real Mega Arcana pack
	{
		run = function()
			G.GAME.round_resets.blind_tags.Small = "tag_charm"
			rebuild_blind_select()
		end,
	},
	{
		until_ = function()
			local small = G.blind_select_opts and G.blind_select_opts.small
			return G.STATE == G.STATES.BLIND_SELECT and small and find_button(small.UIRoot, "skip_blind")
		end,
		timeout = 20,
		run = function()
			find_button(G.blind_select_opts.small.UIRoot, "skip_blind"):click()
		end,
	},
	{
		until_ = function()
			P.note_state()
			return G.STATE == G.STATES.SMODS_BOOSTER_OPENED
				and G.pack_cards and #G.pack_cards.cards > 0
				and #G.hand.cards >= G.hand.config.card_limit -- wait for the whole hand
				and not G.CONTROLLER.locked
		end,
		timeout = 30,
		wait = 1,
		run = function()
			-- same seed, same hand on both sides; host golds the first card, guest the last
			target = P.role == "host" and G.hand.cards[1] or G.hand.cards[#G.hand.cards]
			P.put("target_" .. P.role, name(target))
			local devil = G.pack_cards.cards[1]
			devil:set_ability(G.P_CENTERS.c_devil, true)
			G.hand:unhighlight_all()
			G.hand:add_to_highlighted(target, true)
			G.FUNCS.use_card({ config = { ref_table = devil } })
		end,
	},
	{
		until_ = function()
			return target.config.center_key == "m_gold" and G.STATE == G.STATES.SMODS_BOOSTER_OPENED and not G.CONTROLLER.locked
		end,
		timeout = 20,
		wait = 1,
		run = function(S)
			S.check(true, P.role .. " turned " .. name(target) .. " Gold")
			G.FUNCS.skip_booster()
		end,
	},

	-- next round is the Big blind; grab the deck order right after its shuffle
	{
		until_ = function()
			P.note_state()
			return G.STATE == G.STATES.BLIND_SELECT and G.GAME.blind_on_deck == "Big" and G.blind_select_opts
		end,
		timeout = 30,
		wait = 1,
		run = function()
			local shuffle = CardArea.shuffle
			function CardArea:shuffle(...)
				shuffle(self, ...)
				if self ~= G.deck then return end
				CardArea.shuffle = shuffle
				for i, card in ipairs(self.cards) do
					if card.config.center_key == "m_gold" then drawn_at = #self.cards - i + 1 end -- top of the deck is the end
				end
			end
			G.blind_select_opts.big:get_UIE_by_ID("select_blind_button"):click()
		end,
	},
	{
		until_ = function()
			P.note_state()
			return G.STATE == G.STATES.SELECTING_HAND and drawn_at
		end,
		timeout = 30,
		run = function()
			P.note("gold " .. name(target) .. " is draw " .. drawn_at)
			P.put("drawn_" .. P.role, drawn_at)
		end,
	},
	P.sync("drawn"),
	{
		run = function(S)
			local host, guest = tonumber(P.get("drawn_host")), tonumber(P.get("drawn_guest"))
			S.check(P.get("target_host") ~= P.get("target_guest"), "different Gold cards")
			-- the only shuffle difference between the decks is which card is Gold, so at most one slot apart
			S.check(
				math.abs(host - guest) <= 1,
				("Gold drawn together: host %s at %d, guest %s at %d"):format(
					P.get("target_host"), host, P.get("target_guest"), guest
				)
			)
		end,
	},
	P.snapshot("after_gold_round")
)
