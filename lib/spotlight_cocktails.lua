-- Ordered as announced, newest first. Dates describe the original Spotlight,
-- not availability. Bean's was built into the client; its start date is unknown.
-- Where only the creator is known, use the credit as the label, not a guessed title.
-- Straight apostrophes: the game's font has no curly one and draws nothing for it.
--
-- The picker takes a snapshot from this function. Neither the lobby nor game
-- start looks up an entry: a catalogue change must not change a selected mix.
function PVP.spotlight_cocktails()
	return {
		{
			creator = "Twelve", name = "Twelve's Cocktail", date = "2026-12-11 14:00 UTC", format = "Expanded",
			decks = { "b_zodiac", "b_painted", "b_mp_gradient" },
		},
		{
			creator = "Bacon", name = "Bacon's Cocktail", date = "2026-11-27 03:47 UTC", format = "Expanded",
			decks = { "b_yellow", "b_anaglyph", "b_plasma" },
		},
		{
			creator = "Bean", name = "Bean's Cocktail", format = "Built-in",
			decks = { "b_abandoned", "b_erratic", "b_checkered" },
		},
		{
			creator = "foggy", date = "2026-09-24", format = "Standard",
			decks = { "b_green", "b_plasma", "b_mp_violet" },
		},
		{
			creator = "MasFlowers", date = "2026-08-19", format = "Standard",
			decks = { "b_magic", "b_painted", "b_mp_orange" },
		},
		{
			creator = "StarToad1", date = "2026-08-05", format = "Standard",
			decks = { "b_anaglyph", "b_erratic", "b_black" },
		},
		{
			creator = "AthurSamuraiRitterKönig", date = "2026-06-22", format = "Standard",
			decks = { "b_mp_indigo", "b_mp_violet", "b_erratic" },
		},
		{
			creator = "JBlade", date = "2026-06-08", format = "Standard",
			decks = { "b_red", "b_blue", "b_mp_orange" },
		},
		{
			creator = "oathkeep", date = "2026-05-25", format = "Standard",
			decks = { "b_yellow", "b_zodiac", "b_mp_violet" },
		},
		{
			creator = "KozakBoris", date = "2026-05-11", format = "Standard",
			decks = { "b_red", "b_black", "b_checkered" },
		},
		{
			creator = "BlockAttack", date = "2026-04-27", format = "Standard",
			decks = { "b_painted", "b_mp_violet", "b_mp_orange" },
		},
		{
			creator = "ian", date = "2026-04-13", format = "Standard",
			decks = { "b_abandoned", "b_erratic", "b_mp_indigo" },
		},
		{
			creator = "Fantom", name = "Fantom's Cocktail", date = "2026-03-30", format = "Standard",
			decks = { "b_magic", "b_abandoned", "b_mp_orange" },
		},
		{
			creator = "Jake Balatro", name = "Jake's Cocktail", date = "2026-03-16", format = "Standard",
			decks = { "b_magic", "b_mp_violet", "b_mp_indigo" },
		},
		{
			creator = "Virtualized", name = "Virtualized Cocktail", date = "2026-03-02", format = "Standard",
			decks = { "b_magic", "b_zodiac", "b_mp_heidelberg" },
		},
	}
end
