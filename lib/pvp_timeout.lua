-- A PvP timer that runs out on the timered player plays one random card from their
-- hand as a hand. Taking a hand away without playing it skipped every "hand played"
-- effect (Seltzer, Obelisk, Ice Cream, ...), so a player could stall out the timer
-- to keep those jokers. A forced play goes through the normal play path, so every
-- joker sees it, and one random card is never better than a hand the player picks.
--
-- The play waits until a hand can be played: a run-out during a consumable's
-- animation (Cryptid, a Tarot, ...) plays as soon as the game is back on hand
-- selection. While it waits, discards and consumables are refused, and a hand the
-- player plays first counts as the answer to the run-out.

PVP.PvPTimeout = {}
local T = PVP.PvPTimeout

function T.pending()
	return PVP.GAME.pvp_timeout_pending == true
end

function T.clear()
	PVP.GAME.pvp_timeout_pending = nil
end

-- Runs on the timered side when its PvP timer reaches 0.
function T.on_run_out()
	PVP.GAME.pvp_timeout_pending = true
	T.update()
end

-- A hand was played while a run-out was waiting (the forced one, or the player's own
-- that got in first). The timer starts over like after any hand: the opponent can
-- time again, and the play hook adds the usual per-hand time.
function T.on_hand_played()
	if not T.pending() then return end
	T.clear()
	PVP.GAME.timer_consumed = false
	PVP.GAME.timer_started = false
	PVP.GAME.nemesis_timer_started = false
end

-- True when the game is on hand selection with nothing animating.
local function can_play_now()
	if G.STATE ~= G.STATES.SELECTING_HAND then return false end
	if (G.GAME.STOP_USE or 0) > 0 then return false end
	if G.CONTROLLER.locked and not G.CONTROLLER.locks.frame then return false end
	if G.play and G.play.cards[1] then return false end
	-- A boss debuff alert holds play for a moment and lets go by itself.
	if G.GAME.blind and G.GAME.blind.block_play then return false end
	return G.hand and G.hand.cards[1] ~= nil
end

-- A random hand card, picked by sort_id so the hand's order does not matter. A card
-- the player is dragging is left out unless it is the only one.
function T.pick_card()
	local dragged = G.CONTROLLER and G.CONTROLLER.dragging and G.CONTROLLER.dragging.target
	local candidates = {}
	for _, card in ipairs(G.hand.cards) do
		if card ~= dragged then candidates[#candidates + 1] = card end
	end
	if not candidates[1] then candidates = { dragged } end
	return pseudorandom_element(candidates, pseudoseed("mp_pvp_timeout"))
end

-- Runs every frame; plays the forced hand once the game allows it.
function T.update()
	if not T.pending() then return end
	local round = G.GAME and G.GAME.current_round
	if not PVP.is_pvp_boss() or not round or (round.hands_left or 0) <= 0 then
		T.clear()
		return
	end
	if not can_play_now() then return end

	-- The timer runs in the pause menu too, so a menu cannot hold the play back.
	if G.OVERLAY_MENU then G.FUNCS.exit_overlay_menu() end

	-- The player's own selection is dropped. A card the blind forces into the
	-- selection (Cerulean Bell) stays, and is then the hand.
	G.hand:unhighlight_all()
	if not G.hand.highlighted[1] then
		local card = T.pick_card()
		G.hand:add_to_highlighted(card, true)
		if not G.hand.highlighted[1] then
			G.hand.highlighted[1] = card
			card:highlight(true)
		end
	end
	-- A play the play lock drops leaves the run-out pending; it is tried again next frame.
	G.FUNCS.play_cards_from_highlighted()
end

-- While a run-out waits for its play, the player cannot spend discards or
-- consumables first.
local function guard(name)
	local original = G.FUNCS[name]
	G.FUNCS[name] = function(...)
		if T.pending() then return end
		return original(...)
	end
end
guard("discard_cards_from_highlighted")
guard("use_card")
