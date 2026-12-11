-- The Reserved Parking whose misses don't cancel retriggers (objects/jokers/standard/reserved_parking.lua).
-- No ruleset lists this layer for now, so every ruleset plays vanilla Reserved Parking.
MPAPI.Layer("balanced_parking", {
	banned_silent = {
		"j_reserved_parking",
	},
	reworked_jokers = {
		"j_mp_reserved_parking",
	},
})
