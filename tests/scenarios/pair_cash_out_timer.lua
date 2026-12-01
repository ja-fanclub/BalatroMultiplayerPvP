-- The guest stays on the cash out after the PvP. The host moves on to the next
-- PvP, readies and starts the Ante timer. The guest's timer must tick on the cash
-- out, and running out there must cost the guest a life on both screens.
-- Ante 2 and the skips into ante 3's PvP are fixtures (P.jump_to_pvp).
-- Run with scripts/run_pair.sh pair_cash_out_timer.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local function blind_facts()
	local blind = G.GAME.blind
	return ("state=%s is_pvp_boss=%s in_blind=%s timer=%.1f timer_started=%s nemesis_timer_started=%s"):format(
		tostring(G.STATE),
		tostring(PVP.is_pvp_boss()),
		tostring(blind and blind.in_blind),
		PVP.GAME.timer or -1,
		tostring(PVP.GAME.timer_started),
		tostring(PVP.GAME.nemesis_timer_started)
	)
end

local lives_on_cash_out, timer_at_start

return P.steps(
	P.connect(),
	-- The shortest base the lobby offers, so the run-out comes quickly.
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.timer = true
		config.timer_base_seconds = 30
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.jump_to_pvp(2),
	P.play_pvp_blind(),
	P.sync("pvp_over", 180),

	-- Guest: stay on the cash out.
	P.only("guest", {
		until_ = function()
			return G.STATE == G.STATES.ROUND_EVAL and not G.CONTROLLER.locked
		end,
		timeout = 30,
		run = function(S)
			lives_on_cash_out = PVP.GAME.lives
			P.note("on the cash out: " .. blind_facts())
			S.check(G.STATE == G.STATES.ROUND_EVAL, "guest waits on the cash out")
		end,
	}),

	-- Host: on to ante 3's PvP, ready it, start the Ante timer with the real button.
	P.only("host", P.next_round()),
	P.only("host", P.jump_to_pvp(3)),
	P.only("host", {
		until_ = function()
			local opts = G.blind_select_opts and G.blind_select_opts.boss
			local button = opts and opts:get_UIE_by_ID("select_blind_button")
			if G.STATE == G.STATES.BLIND_SELECT and button and button.config.button == "mp_toggle_ready" then
				if not PVP.GAME.ready_blind then button:click() end
			end
			return PVP.GAME.ready_blind
		end,
		timeout = 60,
		run = function()
			P.note("readied the next PvP: " .. blind_facts())
		end,
	}),
	P.only("host", {
		wait = 0.5,
		run = function(S)
			G.FUNCS.mp_timer_button()
			P.note("pressed the timer: " .. blind_facts())
			S.check(PVP.GAME.timer_started == true, "host's timer button starts the Ante timer")
		end,
	}),

	-- Guest: the start arrives on the cash out, and the timer ticks there.
	P.only("guest", {
		until_ = function()
			return PVP.GAME.nemesis_timer_started
		end,
		timeout = 30,
		run = function(S)
			timer_at_start = PVP.GAME.timer
			P.note("timer start arrived: " .. blind_facts())
			S.check(G.STATE == G.STATES.ROUND_EVAL, "the start arrives while the guest is on the cash out")
		end,
	}),
	P.only("guest", {
		wait = 4,
		run = function(S)
			P.note("4s later: " .. blind_facts())
			S.check(G.STATE == G.STATES.ROUND_EVAL, "guest is still on the cash out")
			S.check(PVP.GAME.timer < timer_at_start - 2, "the Ante timer ticks on the cash out")
		end,
	}),
	P.only("guest", {
		until_ = function()
			return lives_on_cash_out and PVP.GAME.lives < lives_on_cash_out
		end,
		timeout = 60,
		run = function(S)
			P.note("ran out: " .. blind_facts() .. " lives=" .. tostring(PVP.GAME.lives))
			S.check(PVP.GAME.lives == lives_on_cash_out - 1, "running out on the cash out costs one life")
			S.check(G.STATE == G.STATES.ROUND_EVAL, "the life is lost on the cash out")
		end,
	}),

	P.sync("timer_ran_out", 120),
	-- Let the referee's lives reach the host before both sides compare.
	{ wait = 2 },
	P.snapshot("after_cash_out_timer")
)
