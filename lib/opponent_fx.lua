-- PVP.FX: how a card messes with the opponent's game, or reads what they did.
--
-- PVP.FX.give(who, resource, amount, window)
--   who: "self" or "opponent" (your current target). resource: a key of PVP.FX.RESOURCES.
--   No window: applied once, as soon as it arrives (money).
--   { ante = A }: counts for every round of ante A. { ante = A, blind = "Boss" }: just that blind.
--   Nothing gets scheduled or cleaned up. Whenever something arrives, at each ante-up and at each
--   round start we apply "what should count now" minus "what's already applied", so it doesn't
--   matter when a message shows up, and it stops counting once its window is over.
--
-- PVP.FX.report(fact, amount) / PVP.FX.opponent_fact(fact, ante, blind)
--   What the opponent did (e.g. shop spend), added up per blind they had just played.
--
-- PVP.FX.position(): { ante, blind } of the round you're in or just played.
PVP.FX = {}

-- An amount from the other player is capped at this.
PVP.FX.MAX_AMOUNT = 1e6

-- Each one changes the resource by n. `show` also changes what the player has right now, with
-- the counter pop (like Merry Andy). Without it, only what the next round starts with.
PVP.FX.RESOURCES = {
	discards = function(n, show)
		G.GAME.round_resets.discards = G.GAME.round_resets.discards + n
		if show then ease_discard(n) end
	end,
	hands = function(n, show)
		G.GAME.round_resets.hands = G.GAME.round_resets.hands + n
		if show then ease_hands_played(n) end
	end,
	hand_size = function(n)
		G.hand:change_size(n)
	end,
	dollars = function(n)
		ease_dollars(n)
	end,
}

local function fx()
	return PVP.GAME.fx
end

local function fact_key(fact, ante, blind)
	return fact .. "@" .. tostring(ante) .. ":" .. tostring(blind)
end

function PVP.FX.position()
	return fx().at
end

-- Applies what should count now minus what's already applied. A one-blind window only counts
-- while you're in (or just out of) that blind's round.
local function apply_windows(show)
	local state = fx()
	local ante = G.GAME.round_resets.ante
	local blind = state.at and state.at.ante == ante and state.at.blind or nil
	local wanted, kept = {}, {}
	for _, e in ipairs(state.effects) do
		if e.ante == ante and (e.blind == nil or e.blind == blind) then
			wanted[e.resource] = (wanted[e.resource] or 0) + e.amount
		end
		if e.ante >= ante then kept[#kept + 1] = e end
	end
	state.effects = kept
	for resource, apply in pairs(PVP.FX.RESOURCES) do
		local change = (wanted[resource] or 0) - (state.applied[resource] or 0)
		if change ~= 0 then apply(change, show) end
		state.applied[resource] = wanted[resource]
	end
end

-- When something arrives and after each ante-up (ui/game/round.lua), with the pop like 0.5.5.
function PVP.FX.refresh()
	apply_windows(true)
end

-- Round start: before the round reads its hands and discards, so Burglar still clears these.
local new_round_ref = new_round
function new_round()
	if PVP.is_mp_or_practice() then
		fx().at = { ante = G.GAME.round_resets.ante, blind = G.GAME.blind_on_deck }
		apply_windows(false)
	end
	return new_round_ref()
end

local function add(resource, amount, window)
	if window then
		table.insert(fx().effects, { resource = resource, amount = amount, ante = window.ante, blind = window.blind })
		PVP.FX.refresh()
	else
		PVP.FX.RESOURCES[resource](amount, true)
	end
end

-- Disconnects and crashes: every message gets a number from its sender and goes in the sender's
-- replay log (OUT), which the server keeps and sends to a player who comes back (catch_up). A
-- sender that comes back sends its recent ones again (resend). The receiver skips numbers it
-- has seen, and logs what it applied (IN) so a crash rejoin's replay applies it again.
local OUT, IN = "pvp_fx", "pvp_fx_in"

local function args_of(key, p)
	return { key, p.resource or "-", p.fact or "-", p.amount, p.ante or 0, p.blind or "-", p.to or "-" }
end

local function params_of(a)
	local function opt(v, none)
		if v ~= none then return v end
	end
	return {
		id = a[1],
		resource = opt(a[2], "-"),
		fact = opt(a[3], "-"),
		amount = a[4],
		ante = opt(a[5], 0),
		blind = opt(a[6], "-"),
		to = opt(a[7], "-"),
	}
end

local function accept(key, p, log)
	local state = fx()
	local amount = tonumber(p.amount)
	if state.seen[key] or not amount or amount ~= amount then return end
	state.seen[key] = true
	amount = math.max(-PVP.FX.MAX_AMOUNT, math.min(PVP.FX.MAX_AMOUNT, amount))
	if log then PVP.RLOG.record(IN, args_of(key, p)) end
	if p.fact then
		local fact = fact_key(p.fact, p.ante, p.blind)
		state.facts[fact] = (state.facts[fact] or 0) + amount
	elseif PVP.FX.RESOURCES[p.resource] then
		add(p.resource, amount, p.ante and { ante = p.ante, blind = p.blind } or nil)
	end
end

-- From another player, live or from their log. Effects say who they're for; facts only count
-- from your current target.
local function from_player(from, p)
	if from == PVP.self_player_id() or PVP.is_byed() then return end
	if p.fact then
		local target = PVP.current_target_id()
		if target and from ~= target then return end
	elseif p.to and p.to ~= PVP.self_player_id() then
		return
	end
	accept(from .. "#" .. tostring(p.id), p, true)
end

PVP.FX.ACTION = MPAPI.ActionType({
	key = "pvp_fx",
	prefix_config = { key = false },
	parameters = {
		{ key = "id", type = "number", required = true },
		{ key = "amount", type = "number", required = true },
		{ key = "to", type = "string" },
		{ key = "resource", type = "string" },
		{ key = "fact", type = "string" },
		{ key = "ante", type = "number" },
		{ key = "blind", type = "string" },
	},
	on_receive = function(_, from, p)
		from_player(from, p)
	end,
})

MPAPI.playback.register_handler("pvp", OUT, function() end)
-- Only the replayed player's own (a crash rejoin, or whoever you're watching), never the other
-- players' in the same replay.
MPAPI.playback.register_handler("pvp", IN, function(a, ctx)
	if ctx and ctx.is_pov then accept(a[1], params_of(a), false) end
end)

local function broadcast(params)
	local lobby = MPAPI.get_current_lobby()
	if lobby and PVP.LOBBY.code then lobby:action(PVP.FX.ACTION):broadcast(params) end
end

local function send(p)
	local state = fx()
	state.seq = state.seq + 1
	p.id = state.seq
	table.insert(state.outbox, { ante = G.GAME.round_resets.ante, params = p })
	PVP.RLOG.record(OUT, args_of(p.id, p))
	broadcast(p)
end

function PVP.FX.give(who, resource, amount, window)
	assert(PVP.FX.RESOURCES[resource], "PVP.FX: unknown resource " .. tostring(resource))
	if who == "self" then return add(resource, amount, window) end
	if PVP.is_byed() then return end
	window = window or {}
	send({
		to = PVP.current_target_id(),
		resource = resource,
		amount = amount,
		ante = window.ante,
		blind = window.blind,
	})
end

function PVP.FX.report(fact, amount)
	local at = fx().at or { ante = 0, blind = "Boss" } -- before your first blind
	send({ fact = fact, amount = amount, ante = at.ante, blind = at.blind })
end

function PVP.FX.opponent_fact(fact, ante, blind)
	return fx().facts[fact_key(fact, ante, blind)] or 0
end

-- `events` is another player's replay log, as the server sends it after a reconnect or rejoin.
function PVP.FX.catch_up(from, events)
	for _, ev in ipairs(events or {}) do
		if ev.opcode == OUT and type(ev.args) == "table" then from_player(from, params_of(ev.args)) end
	end
end

-- After a reconnect: send this ante's and last ante's messages again.
function PVP.FX.resend()
	local state, kept = fx(), {}
	for _, sent in ipairs(state.outbox) do
		if sent.ante >= G.GAME.round_resets.ante - 1 then
			kept[#kept + 1] = sent
			broadcast(sent.params)
		end
	end
	state.outbox = kept
end
