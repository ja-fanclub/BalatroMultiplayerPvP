-- The Order on one match with main's old deck shuffle, swapped in by the test: Red Seal Glass Q♥ vs J♣, shown, 4 discards in
-- step, shown again. Run this one first.
-- Run with scripts/run_pair.sh pair_order_old.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
return assert(SMODS.load_file("tests/scenarios/lib/order_shuffle.lua", "MultiplayerPvP"))()(P, "old")
