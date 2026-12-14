-- The Challenge Deck: Select opens vanilla's challenge screen, with only
-- the challenges every player has, Select in place of Play, and Back returning to
-- the deck select. The pick is also what the Cocktail's Challenge Deck adds.

local pick = { building = false }

local function picking()
	return pick.building or (G.OVERLAY_MENU and G.OVERLAY_MENU.mp_challenge_pick) or false
end

-- Calls fn with t[key] set to value, then restores it, even if fn errors.
local function with_value(t, key, value, fn, ...)
	local old = t[key]
	t[key] = value
	local ok, ret = pcall(fn, ...)
	t[key] = old
	if not ok then error(ret, 0) end
	return ret
end

-- Vanilla's and this mod's challenges (this mod's only where the lobby shows its content).
function PVP.pickable_challenges()
	local source = G.CHALLENGES or {}
	if G.CHALLENGES_non_mp and PVP.should_hide_mp_content and PVP.should_hide_mp_content() then
		source = G.CHALLENGES_non_mp
	end
	local out = {}
	for _, challenge in ipairs(source) do
		if not challenge.mod or challenge.mod.id == PVP.id then out[#out + 1] = challenge end
	end
	return out
end

-- Points every button that calls `from` at `to`, and swaps one text for another.
local function retarget(node, from, to, text_from, text_to)
	if type(node) ~= "table" then return end
	if node.config then
		if node.config.button == from then node.config.button = to end
		if text_from and node.config.text == text_from then node.config.text = text_to end
	end
	for _, child in ipairs(node.nodes or {}) do
		retarget(child, from, to, text_from, text_to)
	end
end

-- The screen reads G.CHALLENGES by position, so all of it sees the pickable list.
local function with_pickable(orig)
	return function(...)
		if not picking() then return orig(...) end
		local ret = with_value(G, "CHALLENGES", PVP.pickable_challenges(), orig, ...)
		retarget(ret, "start_challenge_run", "mp_pvp_pick_challenge", localize("b_play_cap"), localize("b_select"))
		return ret
	end
end

for _, name in ipairs({ "challenge_list", "challenge_list_page", "challenge_description", "challenge_description_tab" }) do
	G.UIDEF[name] = with_pickable(G.UIDEF[name])
end

-- The deck select, showing this deck.
function PVP.open_deck_select(deck_name)
	local open = PVP.LOBBY.code and G.FUNCS.lobby_choose_deck or G.FUNCS.setup_run
	with_value(PVP, "setup_view_back", deck_name, open, { config = {} })
end

G.FUNCS.mp_pvp_open_challenge_pick = function()
	local def = with_value(pick, "building", true, G.UIDEF.challenge_list)
	retarget(def, "setup_run", "mp_pvp_challenge_pick_back")
	G.SETTINGS.paused = true
	G.FUNCS.overlay_menu({ definition = def })
	G.OVERLAY_MENU.mp_challenge_pick = true
end

G.FUNCS.mp_pvp_challenge_pick_back = function()
	PVP.open_deck_select("Challenge Deck")
end

-- Picking only chooses the challenge; Select on the Challenge Deck plays it.
G.FUNCS.mp_pvp_pick_challenge = function(e)
	local challenge = picking() and PVP.pickable_challenges()[e.config.id]
	if not challenge then return end
	PVP.set_cocktail_challenge(challenge.id)
	PVP.open_deck_select("Challenge Deck")
end

-- Single player: a Cocktail rolls its Challenge Deck the way a private lobby's host does.
local start_run_ref = G.FUNCS.start_run
G.FUNCS.start_run = function(e, args)
	local cocktail = G.GAME.viewed_back and G.GAME.viewed_back.name == "Cocktail Deck"
	if cocktail and not PVP.LOBBY.code and args and not args.savetext and not args.challenge then
		args.challenge = PVP.cocktail_run_challenge(PVP.roll_cocktail_recipe())
	end
	return start_run_ref(e, args)
end

-- Select on the Challenge Deck plays its picked challenge (in a lobby,
-- overrides/run_start.lua publishes it); with none picked yet, the challenge screen.
local start_setup_run_ref = G.FUNCS.start_setup_run
G.FUNCS.start_setup_run = function(e)
	if not (G.GAME.viewed_back and G.GAME.viewed_back.name == "Challenge Deck") then return start_setup_run_ref(e) end
	local picked = PVP.cocktail_picked_challenge()
	if not picked then return G.FUNCS.mp_pvp_open_challenge_pick() end
	local stake = G.viewed_stake or G.PROFILES[G.SETTINGS.profile].MEMORY.stake or 1
	G.FUNCS.start_run(e, { stake = stake, challenge = G.CHALLENGES[get_challenge_int_from_id(picked)] })
end
