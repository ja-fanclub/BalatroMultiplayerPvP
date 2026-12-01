-- The Order on one match with the installed MPAPI's deck shuffle (PR #83): Red Seal Glass Q♥ vs J♣, shown, 4 discards in
-- step, shown again. Run pair_order_old first; this one compares against it.
-- Run with scripts/run_pair.sh pair_order_new.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
return assert(SMODS.load_file("tests/scenarios/lib/order_shuffle.lua", "MultiplayerPvP"))()(P, "new")
