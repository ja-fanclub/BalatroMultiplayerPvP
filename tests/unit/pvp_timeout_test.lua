-- Plain Lua test for lib/pvp_timeout.lua: a PvP timer run-out plays one random card
-- from hand as a hand, once the game allows a play.
-- Run from the repo root: luajit tests/unit/pvp_timeout_test.lua
local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

-- Vanilla's pseudorandom_element: sorts by sort_id, so hand order does not matter.
function pseudorandom_element(t, seed)
	if seed then math.randomseed(seed) end
	local keys = {}
	for k, v in pairs(t) do
		keys[#keys + 1] = { k = k, v = v }
	end
	table.sort(keys, function(a, b)
		return a.v.sort_id < b.v.sort_id
	end)
	local key = keys[math.random(#keys)].k
	return t[key], key
end
function pseudoseed()
	return 42
end

local function card(id)
	local c = { sort_id = id, ability = {}, highlighted = false }
	function c:highlight(on)
		self.highlighted = on
	end
	return c
end

local function hand_area(cards)
	local area = { cards = cards, highlighted = {}, config = { highlighted_limit = 5 } }
	function area:unhighlight_all()
		for i = #self.highlighted, 1, -1 do
			if not self.highlighted[i].ability.forced_selection then
				self.highlighted[i]:highlight(false)
				table.remove(self.highlighted, i)
			end
		end
	end
	function area:add_to_highlighted(c)
		if #self.highlighted < self.config.highlighted_limit then
			self.highlighted[#self.highlighted + 1] = c
			c:highlight(true)
		end
	end
	return area
end

local plays, discards, uses, lock_drops
local function setup(opts)
	opts = opts or {}
	plays, discards, uses, lock_drops = {}, 0, 0, opts.lock_drops or 0
	local cards = {}
	for i = 1, opts.cards or 8 do
		cards[i] = card(i)
	end
	G = {
		STATES = { SELECTING_HAND = 1, PLAY_TAROT = 2, HAND_PLAYED = 3 },
		STATE = 1,
		GAME = { STOP_USE = 0, current_round = { hands_left = opts.hands or 4 }, blind = {} },
		CONTROLLER = { locked = false, locks = {}, dragging = {} },
		hand = hand_area(cards),
		play = { cards = {} },
		FUNCS = {
			discard_cards_from_highlighted = function()
				discards = discards + 1
			end,
			use_card = function()
				uses = uses + 1
			end,
			exit_overlay_menu = function()
				G.OVERLAY_MENU = nil
			end,
		},
	}
	PVP = {
		GAME = { timer = 0, timer_consumed = true, nemesis_timer_started = true, timer_started = false },
		is_pvp_boss = function()
			return opts.pvp_boss ~= false
		end,
	}
	dofile("lib/pvp_timeout.lua")
	-- The PvP play hook (ui/game/timer.lua): the play lock may drop a play; a play
	-- that goes through costs a hand and answers a pending run-out.
	G.FUNCS.play_cards_from_highlighted = function()
		if lock_drops > 0 then
			lock_drops = lock_drops - 1
			return
		end
		local played = {}
		for i, c in ipairs(G.hand.highlighted) do
			played[i] = c.sort_id
		end
		plays[#plays + 1] = played
		G.hand.highlighted = {}
		G.GAME.current_round.hands_left = G.GAME.current_round.hands_left - 1
		G.STATE = G.STATES.HAND_PLAYED
		PVP.PvPTimeout.on_hand_played()
	end
end

-- Plain run-out on hand selection: the player's selection is dropped and one card plays.
setup()
G.hand:add_to_highlighted(G.hand.cards[1])
G.hand:add_to_highlighted(G.hand.cards[2])
PVP.PvPTimeout.on_run_out()
check("run-out plays a hand right away", #plays, 1)
check("exactly one card is played", #plays[1], 1)
check("a hand is spent by the play", G.GAME.current_round.hands_left, 3)
check("run-out is answered", PVP.PvPTimeout.pending(), false)
check("timer can tick again", PVP.GAME.timer_consumed, false)
check("opponent can time again", PVP.GAME.nemesis_timer_started, false)
local first_pick = plays[1][1]

-- Same hand in another order: the same card is picked (seeded, sort_id order).
setup()
local reversed = {}
for i = #G.hand.cards, 1, -1 do
	reversed[#reversed + 1] = G.hand.cards[i]
end
G.hand.cards = reversed
PVP.PvPTimeout.on_run_out()
check("hand order does not change the pick", plays[1][1], first_pick)

-- Run-out during a consumable (Cryptid): waits, refuses discards and consumables,
-- then plays one card once back on hand selection, even above hand size.
setup({ cards = 8 })
G.STATE = G.STATES.PLAY_TAROT
G.GAME.STOP_USE = 1
PVP.PvPTimeout.on_run_out()
check("no play during the consumable", #plays, 0)
check("run-out waits", PVP.PvPTimeout.pending(), true)
G.FUNCS.discard_cards_from_highlighted()
G.FUNCS.use_card()
check("discard refused while waiting", discards, 0)
check("consumable refused while waiting", uses, 0)
G.hand.cards[#G.hand.cards + 1] = card(101)
G.hand.cards[#G.hand.cards + 1] = card(102)
PVP.PvPTimeout.update()
check("still waiting while STOP_USE holds", #plays, 0)
G.STATE = G.STATES.SELECTING_HAND
G.GAME.STOP_USE = 0
PVP.PvPTimeout.update()
check("plays once back on hand selection", #plays, 1)
check("one card from a 10-card hand", #plays[1], 1)
G.FUNCS.discard_cards_from_highlighted()
check("discards work again after the play", discards, 1)

-- Controller locked by an animation: waits.
setup()
G.CONTROLLER.locked = true
PVP.PvPTimeout.on_run_out()
check("waits while the controller is locked", #plays, 0)
G.CONTROLLER.locks.frame = true
PVP.PvPTimeout.update()
check("a one-frame lock does not hold it", #plays, 1)

-- Cards still in the play area: waits.
setup()
G.play.cards = { card(99) }
PVP.PvPTimeout.on_run_out()
check("waits while cards are in play", #plays, 0)
G.play.cards = {}
PVP.PvPTimeout.update()
check("plays once the play area is clear", #plays, 1)

-- A boss debuff alert holds play for a moment.
setup()
G.GAME.blind.block_play = true
PVP.PvPTimeout.on_run_out()
check("waits for block_play", #plays, 0)
G.GAME.blind.block_play = nil
PVP.PvPTimeout.update()
check("plays after block_play lifts", #plays, 1)

-- The player plays their own hand first: that answers the run-out, no second play.
setup()
G.STATE = G.STATES.PLAY_TAROT
PVP.PvPTimeout.on_run_out()
G.STATE = G.STATES.SELECTING_HAND
G.hand:add_to_highlighted(G.hand.cards[3])
G.hand:add_to_highlighted(G.hand.cards[4])
G.FUNCS.play_cards_from_highlighted()
check("own hand answers the run-out", PVP.PvPTimeout.pending(), false)
G.STATE = G.STATES.SELECTING_HAND
PVP.PvPTimeout.update()
check("no forced play after the own hand", #plays, 1)
check("own hand kept its two cards", #plays[1], 2)

-- The play lock drops the forced play: it is tried again next frame.
setup({ lock_drops = 1 })
PVP.PvPTimeout.on_run_out()
check("dropped play leaves the run-out pending", PVP.PvPTimeout.pending(), true)
PVP.PvPTimeout.update()
check("retried play goes through", #plays, 1)

-- A forced-selection card (Cerulean Bell) stays and is the hand.
setup()
G.hand.cards[5].ability.forced_selection = true
G.hand:add_to_highlighted(G.hand.cards[5])
G.hand:add_to_highlighted(G.hand.cards[6])
PVP.PvPTimeout.on_run_out()
check("forced card is played alone", #plays[1], 1)
check("forced card is the one played", plays[1][1], 5)

-- Highlight limit of 0 (a mod): the card is still selected and played.
setup()
G.hand.config.highlighted_limit = 0
PVP.PvPTimeout.on_run_out()
check("plays even with no highlight room", #plays, 1)
check("one card despite no highlight room", #plays[1], 1)

-- The pause menu cannot hold the play back.
setup()
G.OVERLAY_MENU = {}
PVP.PvPTimeout.on_run_out()
check("menu is closed", G.OVERLAY_MENU, nil)
check("plays with the menu open", #plays, 1)

-- A card being dragged is not picked, unless it is the only card.
setup({ cards = 2 })
G.CONTROLLER.dragging.target = G.hand.cards[1]
PVP.PvPTimeout.on_run_out()
check("dragged card is left out", plays[1][1], 2)
setup({ cards = 1 })
G.CONTROLLER.dragging.target = G.hand.cards[1]
PVP.PvPTimeout.on_run_out()
check("only card is played even when dragged", plays[1][1], 1)

-- Empty hand: nothing to play, waits rather than erroring.
setup({ cards = 0 })
PVP.PvPTimeout.on_run_out()
check("empty hand: no play", #plays, 0)

-- No hands left or not the PvP blind: the run-out is dropped.
setup({ hands = 0 })
PVP.PvPTimeout.on_run_out()
check("no hands left: no play", #plays, 0)
check("no hands left: run-out dropped", PVP.PvPTimeout.pending(), false)
setup({ pvp_boss = false })
PVP.PvPTimeout.on_run_out()
check("off the PvP blind: no play", #plays, 0)
check("off the PvP blind: run-out dropped", PVP.PvPTimeout.pending(), false)

-- clear() (stop_timers at PvP start/end) drops a waiting run-out.
setup()
G.STATE = G.STATES.PLAY_TAROT
PVP.PvPTimeout.on_run_out()
PVP.PvPTimeout.clear()
G.STATE = G.STATES.SELECTING_HAND
PVP.PvPTimeout.update()
check("cleared run-out does not play", #plays, 0)

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("all passed")
