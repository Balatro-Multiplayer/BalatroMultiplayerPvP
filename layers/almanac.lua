MPAPI.Layer("almanac", {
	draft_policy = "almanac",
	required_back = "b_mp_almanac",
	allowed_backs = { "b_mp_almanac" },
	allowed_stakes = { "stake_mp_white_minus" },
	-- Read from the ruleset into the lobby metadata (PVP.pvp_lobby_metadata).
	shared_pvp_rules = true,
	-- The Almanac deck is the carrier: no Different Decks, no random loadouts.
	lobby_settings = { deck_mode = { locked = "select" } },
})
