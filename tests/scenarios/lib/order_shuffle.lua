-- The Order's deck shuffle on one match: host and guest with different messy decks, on a fixed
-- seed, 4 discards in step, with the deck view before and after. Used by pair_order_old (main's old shuffle) and
-- pair_order_new (the installed MPAPI, PR #83). Run old first: new then compares against it.
return function(P, version)
local OLD = version == "old"
local SIDE = P.role
-- the old run's gaps, for the new run to compare against
local SAVED = (os.getenv("BMP_PAIR_DIR") or "."):match("^(.*)/[^/]*$") .. "/bmp-order-old.txt"

local SEED = "ORDERPVP"

-- messy decks; count > 1 means copies, like a Death build. Both are 59 cards with 12 enhanced
-- and 3 plain copies, in different groups (host 4/2/2, guest 3/2/3).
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
		{ id = 4, suit = "Clubs", enh = "m_stone", count = 3 },
		{ id = 12, suit = "Diamonds", count = 3 },
		{ id = 7, suit = "Spades", enh = "m_steel", seal = "Purple", edition = "holo" },
		{ id = 5, suit = "Diamonds", enh = "m_lucky" },
		{ id = 4, suit = "Spades", enh = "m_mult" },
		{ id = 8, suit = "Hearts", enh = "m_wild" },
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

-- host on the left half of the main screen, guest on the right
local function place_window()
	local dw, dh = love.window.getDesktopDimensions()
	local top, bar = 30, 28 -- menu bar, title bar
	local w, h = math.floor(dw / 2), dh - top - bar
	love.window.updateMode(w, h)
	love.window.setPosition(SIDE == "host" and 0 or w, top)
end

local order -- the deck right after the Small blind's shuffle
local DISCARDS = 4
local last_discard, discards = 0, 0

-- prints this match's pairs; returns the total and largest gap, and how many pairs
local function report()
	local host, guest = parse(P.get("line_host")), parse(P.get("line_guest"))
	local total, worst, lines = 0, 0, {}
	for k = 1, math.min(#host, #guest) do
		local a, b = host[k], guest[k]
		local gap = math.abs(a.draw - b.draw)
		total, worst = total + gap, math.max(worst, gap)
		lines[#lines + 1] = ("%s line %2d: gap %2d | host %s draw %d | guest %s draw %d"):format(version, k, gap, a.name, a.draw, b.name, b.draw)
		P.note(lines[#lines])
	end
	return total, worst, math.min(#host, #guest), lines
end

return P.steps(
	{
		run = function()
			pcall(place_window)
		end,
	},
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.the_order = true
		config.custom_seed = SEED
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	{
		run = function(S)
			if OLD then use_old_shuffle() end
			upgrade(SPEC[SIDE])
			local seed = tostring(G.GAME.pseudorandom.seed)
			S.check(MPAPI.should_use_the_order(), SIDE .. " has The Order on")
			S.check(seed:find(SEED, 1, true) ~= nil, SIDE .. " plays seed " .. seed)
			P.note(version:upper() .. " shuffle, " .. #G.playing_cards .. " cards")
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
	P.sync("deck_seen"),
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
			banner(version:upper() .. " shuffle")
			P.put("line_" .. SIDE, line(order))
		end,
	},
	P.sync("in_blind"),
	-- both discard the five rightmost (lowest-ranked) cards together, 4 times, about every 1.5 seconds, so the
	-- same draw lands at the same moment in both windows
	{
		until_ = function()
			if discards == DISCARDS then return not G.CONTROLLER.locked and G.STATE == G.STATES.SELECTING_HAND end
			for _, role in ipairs(P.roles) do
				if tonumber(P.get("discards_" .. role) or "0") < discards then return false end
			end
			local now = love.timer.getTime()
			if
				G.STATE == G.STATES.SELECTING_HAND
				and not G.CONTROLLER.locked
				and #G.play.cards == 0
				and #G.hand.cards > 0
				and now - last_discard > 1.5
			then
				last_discard = now
				G.hand:unhighlight_all()
				for i = #G.hand.cards, math.max(1, #G.hand.cards - 4), -1 do
					G.hand:add_to_highlighted(G.hand.cards[i], true)
				end
				G.FUNCS.discard_cards_from_highlighted()
				discards = discards + 1
				P.put("discards_" .. SIDE, discards)
			end
			return false
		end,
		timeout = 120,
		wait = 2,
		run = function(S)
			S.check(true, SIDE .. " discarded " .. DISCARDS .. " times")
		end,
	},
	P.sync("discarded"),
	-- the deck view again, 10 seconds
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
	P.sync("drawn"),
	P.only("host", {
		run = function(S)
			local total, worst, n, lines = report()
			P.note(("%s: total gap %d, largest %d over %d pairs"):format(version, total, worst, n))
			if OLD then
				local file = assert(io.open(SAVED, "w"))
				file:write(total, "\n", worst, "\n", table.concat(lines, "\n"), "\n")
				file:close()
				S.check(true, "old gaps saved for the new run")
				return
			end
			local file = io.open(SAVED, "r")
			if not file then
				S.check(true, "no old run saved; run pair_order_old first to compare")
				return
			end
			local old_total, old_worst = tonumber(file:read("*l")), tonumber(file:read("*l"))
			file:close()
			P.note(("old: total gap %d, largest %d (from the last pair_order_old run)"):format(old_total, old_worst))
			S.check(total < old_total, ("new shuffle keeps pairs closer: total gap %d vs %d"):format(total, old_total))
		end,
	}),
	P.snapshot("after_discards")
)
end
