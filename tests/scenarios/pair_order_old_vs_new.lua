-- roles: new_host new_guest old_host old_guest
-- The Order's deck shuffle, old against new, as four windows: two matches on the same seed.
-- In each match host and guest have different messy decks; the two hosts have the same deck,
-- and so do the two guests. The new match shuffles with the installed MPAPI (the line from
-- MPAPI PR #83); the old match swaps in main's old shuffle (copied below). Everyone shows
-- their deck, then discards through it on the Small blind. What changes is how far apart
-- host's and guest's matching cards are drawn, so the end prints those gaps for both matches.
-- The windows sit 2 by 2 (new match on top, host on the left) and discard in step.
-- Needs MPAPI on the PR #83 branch. Run with scripts/run_pair.sh pair_order_old_vs_new.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local MATCH, SIDE = P.role:match("^(%a+)_(%a+)$")
local NEW = MATCH == "new"
local SEED = "ORDERPVP"

-- messy decks; count > 1 means copies, like a Death build
local SPEC = {
	host = {
		{ id = 13, suit = "Spades", enh = "m_gold", count = 4 },
		{ id = 12, suit = "Hearts", enh = "m_glass", seal = "Red", count = 2 },
		{ id = 6, suit = "Hearts", enh = "m_stone", count = 2 },
		{ id = 14, suit = "Spades", count = 3 },
		{ id = 3, suit = "Clubs", enh = "m_mult", edition = "polychrome" },
		{ id = 11, suit = "Diamonds", enh = "m_steel", seal = "Gold" },
		{ id = 5, suit = "Diamonds", enh = "m_lucky", edition = "foil" },
		{ id = 10, suit = "Spades", enh = "m_bonus" },
	},
	guest = {
		{ id = 11, suit = "Clubs", enh = "m_glass", seal = "Red", count = 3 },
		{ id = 9, suit = "Diamonds", enh = "m_gold", count = 2 },
		{ id = 12, suit = "Diamonds", count = 2 },
		{ id = 7, suit = "Spades", enh = "m_steel", seal = "Purple", edition = "holo" },
		{ id = 5, suit = "Diamonds", enh = "m_lucky" },
		{ id = 4, suit = "Spades", enh = "m_mult" },
		{ id = 8, suit = "Hearts", enh = "m_wild" },
		{ id = 2, suit = "Clubs", seal = "Blue" },
	},
}

-- main's old deck shuffle (api/the_order/shuffle.lua before PR #83): one list per suit+rank
-- (Stone cards share one), upgraded copies first within a list
local STDVAL = {
	centers = { m_stone = 106, m_bonus = 107, m_mult = 108, m_wild = 109, m_gold = 110, m_lucky = 111, m_steel = 112, m_glass = 113 },
	seals = { Gold = 122, Blue = 131, Purple = 140, Red = 149 },
	editions = { foil = 157, holo = 192, polychrome = 227 },
}
local function old_shuffle(list, seed)
	local tables = {}
	for _, v in pairs(list) do
		v.mp_stdval = (STDVAL.centers[v.config.center_key] or 0) + (STDVAL.seals[v.seal or "nil"] or 0)
			+ (STDVAL.editions[v.edition and v.edition.type or "nil"] or 0)
		local key = v.config.center.key == "m_stone" and "Stone" or v.base.suit .. v.base.id
		tables[key] = tables[key] or {}
		tables[key][#tables[key] + 1] = v
	end
	if type(seed) == "string" then seed = pseudoseed(seed) end
	local true_seed = pseudorandom(seed)
	for k, v in pairs(tables) do
		table.sort(v, function(a, b) return a.mp_stdval > b.mp_stdval end)
		local mega_seed = k .. true_seed
		for _, card in ipairs(v) do
			G._MP_UNSAVED_PRNG = true
			card.mp_shuffleval = pseudorandom(mega_seed)
			G._MP_UNSAVED_PRNG = false
		end
		G.GAME.pseudorandom[mega_seed] = nil
	end
	table.sort(list, function(a, b) return a.mp_shuffleval > b.mp_shuffleval end)
end

local function use_old_shuffle()
	local current = pseudoshuffle
	function pseudoshuffle(list, seed)
		if seed and MPAPI.should_use_the_order() then
			local cards = true
			for _, v in pairs(list) do
				if not (type(v) == "table" and v.ability and (v.ability.set == "Default" or v.ability.set == "Enhanced")) then
					cards = false
					break
				end
			end
			if cards then return old_shuffle(list, seed) end
		end
		return current(list, seed)
	end
end

local function upgrade(spec)
	for _, s in ipairs(spec) do
		local base
		for _, card in ipairs(G.playing_cards) do
			if card.base.id == s.id and card.base.suit == s.suit and card.config.center_key == "c_base" and not card.seal and not card.edition then
				base = card
				break
			end
		end
		if s.enh then base:set_ability(G.P_CENTERS[s.enh], nil, true) end
		if s.seal then base:set_seal(s.seal, true, true) end
		if s.edition then base:set_edition({ [s.edition] = true }, true, true) end
		for _ = 2, s.count or 1 do
			G.playing_card = (G.playing_card and G.playing_card + 1) or 1
			local copy = copy_card(base, nil, nil, G.playing_card)
			copy:add_to_deck()
			table.insert(G.playing_cards, copy)
			G.deck:emplace(copy)
		end
	end
	G.deck.config.card_limit = #G.playing_cards
end

-- Which card should meet which: PR #83's line (upgraded first, bigger groups first, upgrade
-- points, rank, suit). Used for both matches, so the old match is measured on the same pairs.
local EDITION = { polychrome = 3000, holo = 25, foil = 20 }
local SEAL = { Red = 2000, Gold = 40, Purple = 30, Blue = 20 }
local ENHANCEMENT = { m_glass = 1500, m_lucky = 20, m_steel = 20, m_wild = 20, m_gold = 20, m_mult = 10, m_bonus = 10 }
local RANK_POS = {}
for i, id in ipairs({ 13, 12, 11, 5, 3, 4, 2, 14, 10, 8, 6, 9, 7 }) do RANK_POS[id] = i end
local PLAIN = "none|c_base|none"

local function combo(c)
	return (c.edition and c.edition.type or "none") .. "|" .. c.config.center_key .. "|" .. (c.seal or "none")
end
local function identity(c) return c.base.suit .. c.base.id .. "|" .. combo(c) end
local function points(c)
	local p = (EDITION[c.edition and c.edition.type] or 0) + (SEAL[c.seal] or 0) + (ENHANCEMENT[c.config.center_key] or 0)
	if c.config.center_key == "m_glass" and c.seal == "Purple" then p = p + 40 end
	return p
end

local RANK = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
local SUIT = { Spades = "♠", Hearts = "♥", Clubs = "♣", Diamonds = "♦" }
local function label(c)
	local parts = {}
	if c.edition then parts[#parts + 1] = c.edition.type end
	if c.seal then parts[#parts + 1] = c.seal .. "-seal" end
	if c.config.center_key ~= "c_base" then parts[#parts + 1] = (G.P_CENTERS[c.config.center_key].name:gsub(" Card", "")) end
	if #parts == 0 then parts[1] = "plain" end
	return table.concat(parts, " ") .. " " .. (RANK[c.base.id] or c.base.id) .. SUIT[c.base.suit]
end

-- "label@draw" for each line card, in line order (identical cards: earliest draw first)
local function line(order)
	local copies, draw = {}, {}
	for i, c in ipairs(order) do
		copies[identity(c)] = (copies[identity(c)] or 0) + 1
		draw[c] = #order - i + 1 -- top of the deck is the end
	end
	local cards = {}
	for _, c in ipairs(order) do
		if combo(c) ~= PLAIN or copies[identity(c)] > 1 then cards[#cards + 1] = c end
	end
	table.sort(cards, function(a, b)
		local ua, ub = combo(a) ~= PLAIN, combo(b) ~= PLAIN
		if ua ~= ub then return ua end
		local na, nb = copies[identity(a)], copies[identity(b)]
		if na ~= nb then return na > nb end
		local pa, pb = points(a), points(b)
		if pa ~= pb then return pa > pb end
		local ra, rb = RANK_POS[a.base.id] or 99, RANK_POS[b.base.id] or 99
		if ra ~= rb then return ra < rb end
		if a.base.suit ~= b.base.suit then return (a.base.suit_nominal or 0) > (b.base.suit_nominal or 0) end
		return draw[a] < draw[b]
	end)
	local out = {}
	for _, c in ipairs(cards) do out[#out + 1] = label(c) .. "@" .. draw[c] end
	return table.concat(out, ";")
end

local function parse(text)
	local out = {}
	for item in (text or ""):gmatch("[^;]+") do
		local name, draw = item:match("^(.*)@(%d+)$")
		out[#out + 1] = { name = name, draw = tonumber(draw) }
	end
	return out
end

local function banner(text)
	pcall(attention_text, { text = text, scale = 0.9, hold = 12, major = G.play, align = "cm", offset = { x = 0, y = -3.2 }, silent = true })
end

local function lobby()
	return MPAPI.get_current_lobby()
end

-- 2 by 2 on the main screen: new match on top, old below; host left, guest right
local function place_window()
	local dw, dh = love.window.getDesktopDimensions()
	local top, bar = 30, 28 -- menu bar, title bar
	local w, h = math.floor(dw / 2), math.floor((dh - top) / 2) - bar
	love.window.updateMode(w, h)
	love.window.setPosition((SIDE == "host" and 0 or 1) * w, top + (NEW and 0 or 1) * (h + bar))
end

local order -- the deck right after the Small blind's shuffle
local last_discard, discards = 0, 0

-- print one match's pairs; returns the total and largest gap, and how many pairs
local function report(match)
	local host, guest = parse(P.get("line_" .. match .. "_host")), parse(P.get("line_" .. match .. "_guest"))
	local total, worst = 0, 0
	for k = 1, math.min(#host, #guest) do
		local a, b = host[k], guest[k]
		local gap = math.abs(a.draw - b.draw)
		total, worst = total + gap, math.max(worst, gap)
		P.note(("%s line %2d: gap %2d | host %s draw %d | guest %s draw %d"):format(match, k, gap, a.name, a.draw, b.name, b.draw))
	end
	return total, worst, math.min(#host, #guest)
end

return P.steps(
	{
		run = function()
			pcall(place_window)
		end,
	},
	P.connect(),
	-- two private lobbies on the same seed: new_host + new_guest, old_host + old_guest
	P.only({ "new_host", "old_host" }, {
		run = function()
			PVP.pvp_create_private_lobby(PVP.GamemodeKey.PVP_NEMESIS)
		end,
	}),
	P.only({ "new_host", "old_host" }, {
		until_ = function()
			return lobby() and lobby().code and lobby().is_host
		end,
		timeout = 20,
		run = function()
			PVP.LOBBY.config.the_order = true
			PVP.LOBBY.config.custom_seed = SEED
			lobby():set_metadata(PVP.pvp_lobby_metadata(PVP.GamemodeKey.PVP_NEMESIS, PVP.LobbyAccess.PRIVATE))
			P.put("lobby_" .. MATCH, lobby().code)
		end,
	}),
	P.only({ "new_guest", "old_guest" }, {
		until_ = function()
			return P.get("lobby_" .. MATCH) ~= nil
		end,
		timeout = 30,
		run = function()
			PVP.pvp_join_lobby(P.get("lobby_" .. MATCH))
		end,
	}),
	{
		until_ = function()
			return lobby() and #lobby():get_players() == 2
		end,
		timeout = 30,
		run = function(S)
			S.check(true, P.role .. " sees both players in " .. tostring(lobby().code))
		end,
	},
	P.sync("in_lobby"),
	P.only({ "new_guest", "old_guest" }, {
		run = function()
			G.FUNCS.mp_pvp_toggle_ready()
			P.put("ready_" .. MATCH, 1)
		end,
	}),
	P.only({ "new_host", "old_host" }, {
		until_ = function()
			return P.get("ready_" .. MATCH) ~= nil
		end,
		timeout = 30,
		wait = 2,
		run = function()
			PVP.pvp_start_match()
		end,
	}),
	P.reach_blind_select(),
	{
		run = function(S)
			if not NEW then use_old_shuffle() end
			upgrade(SPEC[SIDE])
			S.check(MPAPI.should_use_the_order(), P.role .. " has The Order on")
			local seed = tostring(G.GAME.pseudorandom.seed)
			S.check(seed:find(SEED, 1, true) ~= nil, P.role .. " plays seed " .. seed)
			P.note((NEW and "NEW" or "OLD") .. " shuffle, " .. SIDE .. " deck, " .. #G.playing_cards .. " cards")
		end,
	},
	-- look at the deck for 10 seconds
	{
		wait = 1,
		run = function()
			if not pcall(G.FUNCS.deck_info) then G.FUNCS.overlay_menu({ definition = G.UIDEF.deck_info() }) end
		end,
	},
	{
		wait = 10,
		run = function()
			G.FUNCS.exit_overlay_menu()
		end,
	},
	P.sync("decks_seen"),
	{
		until_ = function()
			local small = G.blind_select_opts and G.blind_select_opts.small
			return small and small:get_UIE_by_ID("select_blind_button") and not G.CONTROLLER.locked
		end,
		timeout = 20,
		wait = 1,
		run = function()
			local shuffle = CardArea.shuffle
			function CardArea:shuffle(...)
				shuffle(self, ...)
				if self ~= G.deck then return end
				CardArea.shuffle = shuffle
				order = {}
				for i, card in ipairs(self.cards) do order[i] = card end
			end
			G.blind_select_opts.small:get_UIE_by_ID("select_blind_button"):click()
		end,
	},
	{
		until_ = function()
			P.note_state()
			return G.STATE == G.STATES.SELECTING_HAND and order and not G.CONTROLLER.locked
		end,
		timeout = 30,
		run = function()
			G.GAME.current_round.discards_left = 99
			banner((NEW and "NEW" or "OLD") .. " shuffle, " .. SIDE)
			P.put("line_" .. P.role, line(order))
		end,
	},
	P.sync("all_in_blind"),
	-- all four discard the five leftmost cards together, about every 1.5 seconds, so the
	-- same draw lands at the same moment in every window; a finished deck stops waiting
	{
		until_ = function()
			if #G.deck.cards == 0 and not G.CONTROLLER.locked then
				P.put("discards_" .. P.role, "done")
				return true
			end
			local now = love.timer.getTime()
			for _, role in ipairs(P.roles) do
				local theirs = P.get("discards_" .. role) or "0"
				if theirs ~= "done" and tonumber(theirs) < discards then return false end
			end
			if
				G.STATE == G.STATES.SELECTING_HAND
				and not G.CONTROLLER.locked
				and #G.play.cards == 0
				and #G.hand.cards > 0
				and now - last_discard > 1.5
			then
				last_discard = now
				G.hand:unhighlight_all()
				for i = 1, math.min(5, #G.hand.cards) do
					G.hand:add_to_highlighted(G.hand.cards[i], true)
				end
				G.FUNCS.discard_cards_from_highlighted()
				discards = discards + 1
				P.put("discards_" .. P.role, discards)
			end
			return false
		end,
		timeout = 300,
		run = function(S)
			S.check(true, P.role .. " discarded through the deck")
		end,
	},
	P.sync("drawn", 300),
	P.only("new_host", {
		run = function(S)
			local new_total, new_worst, n = report("new")
			local old_total, old_worst = report("old")
			P.note(("new: total gap %d, largest %d over %d pairs"):format(new_total, new_worst, n))
			P.note(("old: total gap %d, largest %d over %d pairs"):format(old_total, old_worst, n))
			S.check(new_total < old_total, ("new shuffle keeps pairs closer: total gap %d vs %d"):format(new_total, old_total))
		end,
	}),
	P.snapshot("after_discards")
)
