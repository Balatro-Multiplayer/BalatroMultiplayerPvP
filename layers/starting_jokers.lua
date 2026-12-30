-- The native challenge and the layer use the same inventory. Only the
-- challenge queues it when both are selected.
local function starting_jokers(key, jokers)
	MPAPI.Layer(key, {
		jokers = jokers,
		calculate = PVP.on_run_start(key, function(self)
			if G.GAME.challenge ~= "c_mp_" .. key then PVP.grant_starting_jokers(self.jokers) end
		end),
	})
end

starting_jokers("all_must_go", {
	{ id = "j_mp_taxes", eternal = true },
	{ id = "j_campfire", eternal = true },
})
starting_jokers("divination", {
	{ id = "j_vagabond", eternal = true },
})
starting_jokers("psychosis", {
	{ id = "j_madness", eternal = true },
})
starting_jokers("skip_off", {
	{ id = "j_mp_skip_off", eternal = true },
	{ id = "j_throwback", eternal = true },
})
starting_jokers("twin_towers", {
	{ id = "j_obelisk", eternal = true },
	{ id = "j_obelisk", eternal = true },
})
