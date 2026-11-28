-- Two players, alice and bob, running the real lib/opponent_fx.lua and real joker files, each
-- with their own game, plus a relay the test controls. Run tests from the repo root with luajit.
--
--   local pair = Pair.new()
--   pair:load("objects/jokers/pizza.lua")
--   local pizza = pair.alice:hold("j_mp_pizza")
--   pair.alice:round(2, "Boss")                   -- a round starts (ante, blind)
--   pair.alice:calculate(pizza, { mp_end_of_pvp = true })
--   pair:deliver()                                -- what's been sent reaches the other player
--   assert(pair.bob:round(3, "Small"):discards() == 4)
--
-- pair:deliver({ drop = true }) loses what's been sent, p:reconnect() catches p up, and
-- p:crash(p:save()) sends p back to a save and replays its own log.
local Pair = {}

local START_DISCARDS = 3
local noop = function() end
local current, centers, handlers, pending = nil, {}, {}, {}
local colours = setmetatable({}, {
	__index = function()
		return { 1, 1, 1, 1 }
	end,
})

local function copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do
		out[k] = copy(v)
	end
	return out
end

-- Runs fn as this player: their G and PVP.GAME, their id.
local function with(player, fn, ...)
	local before = current
	current = player
	G, PVP.GAME = player.G, player.game
	local result = fn(...)
	current = before
	if before then
		G, PVP.GAME = before.G, before.game
	end
	return result
end

-- Just enough of the game, the API and PvP for the module and the jokers.
local function install_game()
	MPAPI = {
		ActionType = function(def)
			return def
		end,
		Joker = function(def)
			centers["j_mp_" .. def.key] = def
		end,
		playback = {
			register_handler = function(_, opcode, fn)
				handlers[opcode] = fn
			end,
		},
		get_current_lobby = function()
			return {
				action = function()
					return {
						broadcast = function(_, params)
							pending[#pending + 1] = { from = current.id, params = copy(params) }
						end,
					}
				end,
			}
		end,
	}
	SMODS = { Atlas = noop }
	localize = function(key)
		return key
	end
	ease_discard = function(n)
		G.GAME.current_round.discards_left = (G.GAME.current_round.discards_left or 0) + n
	end
	new_round = function()
		G.GAME.current_round.discards_left = G.GAME.round_resets.discards
	end
	PVP = {
		LOBBY = { code = "TEST", config = { pvp_start_round = 2 } },
		RLOG = {
			record = function(opcode, args)
				current.log[#current.log + 1] = { opcode = opcode, args = copy(args) }
			end,
		},
		is_mp_or_practice = function()
			return true
		end,
		is_phantom = function(card)
			return card.ability.mp_phantom == true
		end,
		is_byed = function()
			return false
		end,
		self_player_id = function()
			return current.id
		end,
		current_target_id = function()
			return current.opponent.id
		end,
	}
	dofile("lib/opponent_fx.lua")
end

local Player = {}
Player.__index = Player

local function new_player(id)
	local p = setmetatable({ id = id, log = {} }, Player)
	p.game = { fx = { effects = {}, applied = {}, facts = {}, seen = {}, outbox = {}, seq = 0 } }
	p.G = {
		C = colours,
		GAME = { round_resets = { ante = 1, discards = START_DISCARDS }, current_round = {} },
		jokers = { cards = {} },
	}
	return p
end

-- Gives p a joker that's been loaded.
function Player:hold(key)
	local center = assert(centers[key], "not loaded: " .. key)
	local card = {
		config = { center = center },
		ability = copy(center.config or {}),
		remove_from_deck = noop,
		start_dissolve = noop,
	}
	table.insert(self.G.jokers.cards, card)
	return card
end

-- A round starts for p, like select_blind.
function Player:round(ante, blind)
	with(self, function()
		G.GAME.round_resets.ante, G.GAME.blind_on_deck = ante, blind
		new_round()
	end)
	return self
end

-- End of a Boss blind: p's ante goes up (ui/game/round.lua does the refresh).
function Player:ante_up()
	with(self, function()
		G.GAME.round_resets.ante = G.GAME.round_resets.ante + 1
		PVP.FX.refresh()
	end)
	return self
end

function Player:discards()
	return self.G.GAME.current_round.discards_left
end

function Player:calculate(card, context)
	return with(self, function()
		return card.config.center:calculate(card, context)
	end)
end

function Player:dollar_bonus(card)
	return with(self, function()
		return card.config.center:calc_dollar_bonus(card) or 0
	end)
end

-- What the game reports when p sells a card (overrides/game.lua) or leaves a shop (lovely).
function Player:sells(count)
	for _ = 1, count or 1 do
		with(self, PVP.FX.report, "sold", 1)
	end
end

function Player:leaves_shop(spent)
	with(self, PVP.FX.report, "shop_spent", spent)
end

-- p comes back after a drop: gets the other player's log, resends its own recent stuff.
function Player:reconnect()
	with(self, function()
		PVP.FX.catch_up(self.opponent.id, self.opponent.log)
		PVP.FX.resend()
	end)
	self.pair:deliver()
end

function Player:save()
	return { game = copy(self.game), G = copy(self.G), log = #self.log }
end

-- A crash rejoin: back to the save, then p's own log since then replayed.
function Player:crash(save)
	self.game, self.G = copy(save.game), copy(save.G)
	for i = save.log + 1, #self.log do
		local ev = self.log[i]
		if handlers[ev.opcode] then with(self, handlers[ev.opcode], ev.args, { is_pov = true }) end
	end
end

function Pair.new()
	install_game()
	centers, pending = {}, {}
	local pair = { alice = new_player("alice"), bob = new_player("bob") }
	pair.alice.opponent, pair.bob.opponent = pair.bob, pair.alice
	pair.alice.pair, pair.bob.pair = pair, pair
	G, PVP.GAME = pair.alice.G, pair.alice.game
	return setmetatable(pair, { __index = Pair })
end

function Pair:load(path)
	dofile(path)
end

-- Everything sent so far reaches the other player, unless `drop`.
function Pair:deliver(opts)
	local batch = pending
	pending = {}
	if opts and opts.drop then return end
	for _, m in ipairs(batch) do
		local to = m.from == "alice" and self.bob or self.alice
		with(to, PVP.FX.ACTION.on_receive, nil, m.from, m.params)
	end
end

local failures = 0
function Pair.check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

function Pair.finish(name)
	if failures > 0 then
		print(("%s: %d failure(s)"):format(name, failures))
		os.exit(1)
	end
	print(name .. ": ok")
end

return Pair
