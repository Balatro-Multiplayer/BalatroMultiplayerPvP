SMODS.Back({
	key = "cocktail",
	config = {},
	atlas = "mp_decks",
	pos = { x = 4, y = 0 },
	mod_whitelist = {
		[PVP.id] = true,
		Cryptid = true,
		aikoyorisshenanigans = true,
		allinjest = true,
	},
	deck_blacklist = {
		b_challenge = true,
		b_mp_cocktail = true,
		b_cry_antimatter = true,
		b_akyrs_hardcore_challenges = true,
	},
	apply = function(self)
		-- we need to fucking generate the seed early this is infuriating
		local seed = G._MP_SET_SEED
		local seeded = false
		if seed then seeded = true end
		G.GAME.pseudorandom.seed = seed or generate_starting_seed()
		G.GAME.modifiers.mp_cocktail = {}
		G.GAME.modifiers.mp_cocktail_sticker = {}
		local decks, forced = PVP.get_cocktail_decks(true)
		pseudoshuffle(decks, pseudoseed("mp_cocktail"))
		local back = G.GAME.selected_back
		-- A recipe's challenge goes first: the decks build on top of it.
		local run_challenge = PVP.cocktail_starting_challenge
		if run_challenge then PVP.apply_cocktail_challenge(run_challenge.mp_cocktail_full, back) end

		local function add_deck(num, deck, sticker)
			G.GAME.modifiers.mp_cocktail[num] = deck
			if sticker then G.GAME.modifiers.mp_cocktail_sticker[num] = deck end
			if deck == "b_checkered" then -- hardcoded because cringe
				G.E_MANAGER:add_event(Event({
					func = function()
						for k, v in pairs(G.playing_cards) do
							if v.base.suit == "Clubs" then v:change_suit("Spades") end
							if v.base.suit == "Diamonds" then v:change_suit("Hearts") end
						end
						return true
					end,
				}))
			end
		end

		for i = 1, #forced do
			add_deck(i, forced[i], true)
		end
		for i = 1, math.min(3 - #forced, #decks) do
			add_deck(#forced + i, decks[i], PVP.cocktail_cfg_readpos("show", true) ~= "H" and true or false)
		end
		local function merge(t1, t2, safe)
			local t3 = {}
			for k, v in pairs(t1) do
				if type(v) == "table" then
					t3[k] = merge(v, {})
				else
					t3[k] = v
				end
			end
			for k, v in pairs(t2) do
				local existing = t3[k]

				if type(existing) == "number" and type(v) == "number" then
					t3[k] = existing + v
				elseif type(existing) == "table" and type(v) == "table" then
					t3[k] = merge(existing, v, true) -- risky but it works...
				else
					if type(v) == "table" then
						t3[k] = merge(v, {})
					else
						local index = safe and #t3 + 1 or k
						t3[index] = v
					end
				end
			end
			return t3
		end
		for i = 1, #G.GAME.modifiers.mp_cocktail do
			back.effect.config = merge(back.effect.config, G.P_CENTERS[G.GAME.modifiers.mp_cocktail[i]].config)
			if back.effect.config.voucher then
				back.effect.config.vouchers = back.effect.config.vouchers or {}
				back.effect.config.vouchers[#back.effect.config.vouchers + 1] = back.effect.config.voucher
				back.effect.config.voucher = nil
			end
			local obj = G.P_CENTERS[G.GAME.modifiers.mp_cocktail[i]]
			if obj.apply and type(obj.apply) == "function" then obj:apply(back) end

			-- aikoshen exception because this code runs before apply_to_run orig (why?)
			if back.effect.config.akyrs_starting_letters then
				G.GAME.starting_params.akyrs_starting_letters = back.effect.config.akyrs_starting_letters
			end
			if back.effect.config.akyrs_letters_no_uppercase then
				G.GAME.starting_params.akyrs_letters_no_uppercase = back.effect.config.akyrs_letters_no_uppercase
			end

			-- all in jest exception for patchwork deck
			if G.GAME.modifiers.mp_cocktail[i] == "b_aij_patchwork" then
				G.GAME.modifiers.b_aij_patchwork = true
			end
		end
		if run_challenge then PVP.fit_cocktail_decks_to_challenge(run_challenge, back) end
		-- Small World's swap of a banned or owned starting voucher, which a challenge's bans need too.
		if PVP.is_layer_active("smallworld") or run_challenge then PVP.apply_fake_back_vouchers(back) end
		back.effect.mp_cocktailed = true
		if PVP.cocktail_check_edited() then G.GAME.seeded = true end
	end,
	calculate = function(self, back, context)
		for i = 1, #G.GAME.modifiers.mp_cocktail do
			back:change_to(G.P_CENTERS[G.GAME.modifiers.mp_cocktail[i]])
			local ret1, ret2 = back:trigger_effect(context)
			back:change_to(G.P_CENTERS["b_mp_cocktail"])
			if ret1 or ret2 then return ret1, ret2 end
		end
	end,
	mp_credits = { art = { "aura!", "shai1n" }, code = { "Toneblock" } },
})

-- honestly this could have been a list
-- whatever
local sticker_x_pos = {
	b_red = 0,
	b_blue = 1,
	b_yellow = 2,
	b_green = 3,
	b_black = 4,
	b_magic = 5,
	b_nebula = 6,
	b_ghost = 7,
	b_abandoned = 8,
	b_checkered = 9,
	b_zodiac = 10,
	b_painted = 11,
	b_anaglyph = 12,
	b_plasma = 13,
	b_erratic = 14,
	b_mp_orange = 15,
	b_mp_indigo = 16,
	b_mp_violet = 17,
	b_mp_white = 18,
	b_mp_oracle = 19,
	b_mp_gradient = 20,
	b_mp_heidelberg = 21,
	b_mp_echodeck = 22,
	b_challenge = 25,
}

-- Reject unsupported recipes as a whole: every player must apply the same decks.
function PVP.receive_cocktail_recipe(recipe)
	if recipe == nil or recipe == false then
		PVP.LOBBY.deck.cocktail_recipe = nil
		return true
	end
	local err
	if
		type(recipe) ~= "table"
		or type(recipe.decks) ~= "table"
		or #recipe.decks < 1
		or #recipe.decks > 3
		or (recipe.name ~= nil and type(recipe.name) ~= "string")
	then
		err = "Invalid Cocktail recipe."
	else
		local seen = {}
		for _, key in ipairs(recipe.decks) do
			local center = G.P_CENTERS[key]
			-- One challenge may stand in for a deck.
			if not center and not seen.challenge and PVP.find_challenge(key) then
				seen.challenge = true
			elseif not center or center.set ~= "Back" or key == "b_mp_cocktail" or seen[key] then
				err = "Unsupported Cocktail deck: " .. tostring(key)
				break
			end
			seen[key] = true
		end
	end
	if err then
		PVP.pvp_leave_lobby()
		PVP.UI.UTILS.overlay_message(err .. " Please check that all players have the same mods.")
		return false
	end
	local decks = {}
	for i, key in ipairs(recipe.decks) do
		decks[i] = key
	end
	PVP.LOBBY.deck.cocktail_recipe = { name = recipe.name, decks = decks }
	return true
end

function PVP.cocktail_recipe()
	local recipe = PVP.LOBBY.code and PVP.LOBBY.deck.cocktail_recipe
	if not recipe then return nil end
	local decks = {}
	for i, key in ipairs(recipe.decks) do
		decks[i] = key
	end
	return { name = recipe.name, decks = decks }
end

-- A recipe's decks, and the challenge id its deck list may hold.
function PVP.split_cocktail_recipe(recipe)
	local decks, challenge = {}, nil
	for _, key in ipairs(recipe.decks) do
		if G.P_CENTERS[key] then
			decks[#decks + 1] = key
		else
			challenge = key
		end
	end
	return decks, challenge
end

-- The challenge with this id (G.CHALLENGES holds vanilla's and every mod's), or nil.
function PVP.find_challenge(id)
	for _, challenge in ipairs(G.CHALLENGES or {}) do
		if challenge.id == id then return challenge end
	end
	return nil
end

-- A Cocktail with a challenge: the challenge is the base and the decks build on
-- top of it. The game applies a challenge after the deck, so the run starts with
-- a copy that keeps only what the game must still do (starting cards, jokers,
-- consumables, vouchers) on the Cocktail deck. The Cocktail's apply does the
-- rest, before its decks: PVP.apply_cocktail_challenge.
function PVP.cocktail_run_challenge()
	local recipe = PVP.cocktail_recipe()
	local challenge = recipe and PVP.find_challenge(select(2, PVP.split_cocktail_recipe(recipe)))
	if not challenge then return nil end
	local deck = { type = G.P_CENTERS.b_mp_cocktail.name }
	for k, v in pairs(challenge.deck or {}) do
		if k ~= "type" then deck[k] = v end
	end
	-- Abandoned and Erratic change these cards, so they get a copy of their own.
	if challenge.deck and challenge.deck.cards then
		deck.cards = {}
		for i, card in ipairs(challenge.deck.cards) do
			deck.cards[i] = copy_table(card)
		end
	end
	return {
		id = challenge.id,
		name = challenge.name,
		jokers = challenge.jokers,
		consumeables = challenge.consumeables,
		vouchers = challenge.vouchers,
		deck = deck,
		mp_cocktail_full = challenge,
	}
end

local function resolve(list)
	if type(list) == "function" then return list() end
	return list or {}
end

-- The challenge's rules and bans, as Game:start_run applies them. A rule that
-- sets a starting value (hands, joker slots, ...) replaces the base game's value
-- and keeps what the stake has already changed.
function PVP.apply_cocktail_challenge(challenge, back)
	local game = G.GAME
	game.modifiers.mp_cocktail_challenge = challenge.id
	local rules = challenge.rules or {}
	local base = get_starting_params()
	for _, v in ipairs(rules.modifiers or {}) do
		local now, default = game.starting_params[v.id], base[v.id]
		if type(now) == "number" and type(default) == "number" and type(v.value) == "number" then
			game.starting_params[v.id] = v.value + (now - default)
		else
			game.starting_params[v.id] = v.value
		end
	end
	for _, v in ipairs(rules.custom or {}) do
		if v.id == "no_reward" then
			game.modifiers.no_blind_reward = game.modifiers.no_blind_reward or {}
			game.modifiers.no_blind_reward.Small = true
			game.modifiers.no_blind_reward.Big = true
			game.modifiers.no_blind_reward.Boss = true
		elseif v.id == "no_reward_specific" then
			game.modifiers.no_blind_reward = game.modifiers.no_blind_reward or {}
			game.modifiers.no_blind_reward[v.value] = true
		elseif v.value then
			game.modifiers[v.id] = v.value
		elseif v.id == "no_shop_jokers" then
			game.joker_rate = 0
		else
			game.modifiers[v.id] = true
		end
	end
	local restrictions = challenge.restrictions or {}
	for _, list in ipairs({ "banned_cards", "banned_tags", "banned_other" }) do
		for _, v in ipairs(resolve(restrictions[list])) do
			game.banned_keys[v.id] = true
			for _, id in ipairs(v.ids or {}) do
				game.banned_keys[id] = true
			end
		end
	end
	-- A mod challenge's own setup. Some repaint the deck; the Cocktail keeps its look.
	if type(challenge.apply) == "function" then
		local atlas, pos = back.atlas, back.pos
		challenge:apply()
		back.atlas, back.pos = atlas, pos
	end
end

-- After the decks: a deck never hands out what the challenge bans, and the
-- challenge's own starting cards go through Abandoned and Erratic. Erratic
-- changes a card's rank and suit only; its enhancement, edition and seal stay.
function PVP.fit_cocktail_decks_to_challenge(run_challenge, back)
	local config = back.effect.config
	if config.consumables then
		local kept = {}
		for _, key in ipairs(config.consumables) do
			if not G.GAME.banned_keys[key] then kept[#kept + 1] = key end
		end
		config.consumables = kept
	end
	local cards = run_challenge.deck.cards
	if not cards then return end
	if config.remove_faces then
		local kept = {}
		for _, card in ipairs(cards) do
			if card.r ~= "J" and card.r ~= "Q" and card.r ~= "K" then kept[#kept + 1] = card end
		end
		run_challenge.deck.cards = kept
		cards = kept
	end
	if config.randomize_rank_suit then
		for _, card in ipairs(cards) do
			local _, key = pseudorandom_element(G.P_CARDS, pseudoseed("erratic"))
			card.s, card.r = key:sub(1, 1), key:sub(3, 3)
		end
	end
end

-- The run a Cocktail challenge starts with, while it is starting (set by the
-- lobby's run start, read by the Cocktail's apply).
PVP.cocktail_starting_challenge = nil

-- The game's challenge tab (the run info) shows the whole challenge, not the
-- copy the run started with.
if Game then
	local start_run_ref = Game.start_run
	function Game:start_run(args)
		local run_challenge = args and args.challenge
		local full = run_challenge and run_challenge.mp_cocktail_full
		PVP.cocktail_starting_challenge = full and run_challenge or nil
		local ret = start_run_ref(self, args)
		PVP.cocktail_starting_challenge = nil
		if full and not (args and args.savetext) and self.GAME then self.GAME.challenge_tab = full end
		return ret
	end
end

-- The challenge last picked on the Challenge Deck, if the game still offers it.
function PVP.cocktail_picked_challenge()
	local id = PVP.config and PVP.config.cocktail_challenge
	if type(id) ~= "string" or id == "" then return nil end
	for _, challenge in ipairs(PVP.pickable_challenges()) do
		if challenge.id == id then return id end
	end
	return nil
end

function PVP.set_cocktail_challenge(id)
	PVP.config.cocktail_challenge = id or ""
	SMODS.save_mod_config(PVP)
end

local roll = PVP.new_rng()

-- Private lobbies share the host's forced decks plus random picks, up to three.
-- The Challenge Deck's slot holds the challenge picked on it.
function PVP.roll_cocktail_recipe()
	local pool, decks = {}, {}
	local challenge = PVP.cocktail_picked_challenge()
	for i, key in ipairs(PVP.get_cocktail_decks()) do
		local pos = (key ~= "b_challenge" or challenge) and PVP.cocktail_cfg_readpos(i)
		if key == "b_challenge" then key = challenge end
		if pos == "2" and #decks < 3 then
			decks[#decks + 1] = key
		elseif pos == "1" then
			pool[#pool + 1] = key
		end
	end
	while #decks < 3 and #pool > 0 do
		decks[#decks + 1] = table.remove(pool, roll(#pool))
	end
	if #decks == 0 then return nil end
	return { decks = decks }
end

function PVP.get_cocktail_decks(cull)
	local recipe = cull and PVP.cocktail_recipe()
	if recipe then return {}, (PVP.split_cocktail_recipe(recipe)) end
	local ret = {}
	local forced = {}
	for k, v in pairs(G.P_CENTERS) do
		if v.set == "Back" and not G.P_CENTERS["b_mp_cocktail"].deck_blacklist[k] then
			if not (v.mod and not G.P_CENTERS["b_mp_cocktail"].mod_whitelist[v.mod.id]) then ret[#ret + 1] = k end
		end
	end
	table.sort(ret, function(a, b)
		return G.P_CENTERS[a].order < G.P_CENTERS[b].order
	end)
	-- The picker's last entry: the challenge picked on the Challenge Deck. Never a deck to play.
	if cull == nil and G.P_CENTERS.b_challenge then ret[#ret + 1] = "b_challenge" end
	if cull then
		local _ret = {}
		for i, v in ipairs(ret) do
			if PVP.cocktail_cfg_readpos(i, true) == "1" then
				_ret[#_ret + 1] = ret[i]
			elseif PVP.cocktail_cfg_readpos(i, true) == "2" then
				forced[#forced + 1] = ret[i]
			end
		end
		ret = _ret
	end
	return ret, forced
end

local change_to_ref = Back.change_to
function Back:change_to(new_back)
	if self.effect.mp_cocktailed then
		local t = copy_table(self.effect.config)
		local ret = change_to_ref(self, new_back)
		self.effect.config = copy_table(t)
		self.effect.mp_cocktailed = true
		return ret
	end
	return change_to_ref(self, new_back)
end

local function is_cocktail_select(card)
	if Galdur then
		return Galdur.run_setup
			and card.area == Galdur.run_setup.selected_deck_area
			and card.config.center.key == "b_mp_cocktail"
	else
		return G.GAME.viewed_back
			and G.GAME.viewed_back.effect
			and G.GAME.viewed_back.effect.center.key == "b_mp_cocktail"
			and card.facing == "back"
	end
end

local click_ref = Card.click
function Card:click() -- i'd rather deal with the cardarea but this is fine i suppose
	click_ref(self)
	if G.STAGE == G.STAGES.MAIN_MENU then
		-- The decks inside the picker are face down too; only the deck select's opens it.
		if is_cocktail_select(self) and not self.mp_cocktail_select then PVP.open_cocktail_menu() end
	end
end

-- Back from the picker: the deck select, on the Cocktail (a lobby's deck select
-- would otherwise show the lobby's deck).
G.FUNCS.mp_cocktail_picker_back = function(e)
	if not PVP.LOBBY.code then return G.FUNCS.setup_run(e) end
	PVP.open_deck_select(G.P_CENTERS.b_mp_cocktail.name)
end

-- The Cocktail picker: every deck it can mix, then the Challenge Deck.
function PVP.open_cocktail_menu()
	do
		do
			-- boilerplate robbed from cryptid's decaying corpse
			if G.cocktail_select then
				for i = 1, #G.cocktail_select do
					G.cocktail_select[i]:remove()
					G.cocktail_select[i] = nil
				end
			end
			G.cocktail_select = {}
			for i = 1, 2 do
				G.cocktail_select[i] = CardArea(
					G.ROOM.T.x + 0.2 * G.ROOM.T.w / 1.5,
					G.ROOM.T.h,
					5.3 * G.CARD_W,
					1.03 * G.CARD_H,
					{ card_limit = 5, type = "title", highlight_limit = 999, collection = true }
				)
			end
			local decks = PVP.get_cocktail_decks()
			local cfg = PVP.config
			for i, v in ipairs(decks) do
				local row = math.floor((((i - 1) / #decks) * 2) + 1)
				G.GAME.viewed_back = MPAPI.back_for_key(v)
				local card = Card(
					G.ROOM.T.x + 0.2 * G.ROOM.T.w / 2,
					G.ROOM.T.h,
					G.CARD_W,
					G.CARD_H,
					pseudorandom_element(G.P_CARDS),
					G.P_CENTERS.c_base,
					{ playing_card = i, bypass_back = G.P_CENTERS[v].pos }
				)
				G.cocktail_select[row]:emplace(card)
				card.sprite_facing = "back"
				card.facing = "back"
				card.mp_cocktail_select = v
				local num = PVP.cocktail_cfg_readpos(i)
				card.highlighted = tonumber(num) >= 1 and true or false
				card.mp_cocktail_forced = num == "2" and true or false
			end
			G.GAME.viewed_back = MPAPI.back_for_key("b_mp_cocktail")
			PVP.show_cocktail_decks = PVP.cocktail_cfg_readpos("show") ~= "H" and true or false
			deck_tables = {}
			for i = 1, #G.cocktail_select do
				deck_tables[i] = {
					n = G.UIT.R,
					config = { align = "cm", padding = 0, no_fill = true },
					nodes = {
						{ n = G.UIT.O, config = { object = G.cocktail_select[i] } },
					},
				}
			end
			local t = create_UIBox_generic_options({
				back_func = "mp_cocktail_picker_back",
				snap_back = true,
				contents = {
					{
						n = G.UIT.R,
						config = {
							padding = 0.0,
							align = "cl",
						},
						nodes = {
							create_toggle({
								id = "show_cocktail_decks",
								label = "Show active decks during run",
								ref_table = PVP,
								ref_value = "show_cocktail_decks",
								callback = function(bool)
									PVP.cocktail_cfg_edit(bool, "show")
								end,
							}),
						},
					},
					{ n = G.UIT.R, config = { align = "cl", padding = 0.4, minh = 0.4 } }, -- empty space row because i'm bad at ui
					{
						n = G.UIT.R,
						config = { align = "cm", minw = 2.5, padding = 0.1, r = 0.1, colour = G.C.BLACK, emboss = 0.05 },
						nodes = deck_tables,
					},
					{
						n = G.UIT.R,
						config = { align = "cl", padding = 0 },
						nodes = {
							{
								n = G.UIT.T,
								config = { text = localize("k_cocktail_select"), scale = 0.48, colour = G.C.WHITE },
							},
						},
					},
					{
						n = G.UIT.R,
						config = { align = "cl", padding = 0 },
						nodes = {
							{
								n = G.UIT.T,
								config = { text = localize("k_cocktail_shiftclick"), scale = 0.32, colour = G.C.WHITE },
							},
						},
					},
					{
						n = G.UIT.R,
						config = { align = "cl", padding = 0 },
						nodes = {
							{
								n = G.UIT.T,
								config = { text = localize("k_cocktail_rightclick"), scale = 0.32, colour = G.C.WHITE },
							},
						},
					},
				},
			})
			G.FUNCS.overlay_menu({
				definition = t,
			})
		end
	end
end

local draw_ref = Card.draw
function Card:draw(layer)
	draw_ref(self, layer)
	if G.STAGE == G.STAGES.MAIN_MENU then
		if not self.children.view_deck then
			self.children.view_deck = UIBox({
				definition = {
					n = G.UIT.ROOT,
					config = { align = "cm", padding = 0.1, r = 0.1, colour = G.C.CLEAR },
					nodes = {
						{
							n = G.UIT.R,
							config = {
								align = "cm",
								padding = 0.05,
								r = 0.1,
								colour = adjust_alpha(G.C.BLACK, 0.5),
								func = "set_button_pip",
								focus_args = { button = "triggerright", orientation = "bm", scale = 0.6 },
								button = "deck_info",
							},
							nodes = {
								{
									n = G.UIT.R,
									config = { align = "cm", maxw = 2 },
									nodes = {
										{
											n = G.UIT.T,
											config = {
												text = localize("k_edit"),
												scale = 0.48,
												colour = G.C.WHITE,
												shadow = true,
											},
										},
									},
								},
								{
									n = G.UIT.R,
									config = { align = "cm", maxw = 2 },
									nodes = {
										{
											n = G.UIT.T,
											config = {
												text = localize("k_deck"),
												scale = 0.38,
												colour = G.C.WHITE,
												shadow = true,
											},
										},
									},
								},
							},
						},
					},
				},
				config = { align = "cm", offset = { x = 0, y = 0 }, major = self, parent = self },
			})
			self.children.view_deck.states.collide.can = false
		end
		local bool = self.states.hover.is and is_cocktail_select(self)
		self.children.view_deck.states.visible = bool
	end
end

SMODS.DrawStep({
	key = "mp_cocktail_forced",
	order = 5,
	func = function(self)
		if self.mp_cocktail_forced then self.children.back:draw_shader("foil", nil, self.ARGS.send_to_shader) end
	end,
	conditions = { vortex = false, facing = "back" },
})

local hover_ref = Card.hover
function Card:hover()
	hover_ref(self)
	if self.mp_cocktail_select then
		self.ability_UIBox_table = self:generate_UIBox_ability_table()
		self.config.h_popup = G.UIDEF.card_h_popup(self)
		self.config.h_popup_config = self:align_h_popup()
		Node.hover(self)
	end
end

-- A base-game deck's description numbers, as Back:generate_UI fills them (it needs a live Back).
local function base_deck_vars(center)
	local name = center.name
	if name == "Challenge Deck" then
		local id = PVP.cocktail_picked_challenge()
		return { id and localize(id, "challenge_names") or localize("k_none") }
	end
	if name == "Blue Deck" then return { center.config.hands } end
	if name == "Red Deck" then return { center.config.discards } end
	if name == "Yellow Deck" then return { center.config.dollars } end
	if name == "Green Deck" then return { center.config.extra_hand_bonus, center.config.extra_discard_bonus } end
	if name == "Black Deck" then return { center.config.joker_slot, -center.config.hands } end
	if name == "Magic Deck" then
		return {
			localize({ type = "name_text", key = "v_crystal_ball", set = "Voucher" }),
			localize({ type = "name_text", key = "c_fool", set = "Tarot" }),
		}
	end
	if name == "Nebula Deck" then
		return { localize({ type = "name_text", key = "v_telescope", set = "Voucher" }), -1 }
	end
	if name == "Zodiac Deck" then
		return {
			localize({ type = "name_text", key = "v_tarot_merchant", set = "Voucher" }),
			localize({ type = "name_text", key = "v_planet_merchant", set = "Voucher" }),
			localize({ type = "name_text", key = "v_overstock_norm", set = "Voucher" }),
		}
	end
	if name == "Painted Deck" then return { center.config.hand_size, center.config.joker_slot } end
	if name == "Anaglyph Deck" then return { localize({ type = "name_text", key = "tag_double", set = "Tag" }) } end
	if name == "Plasma Deck" then return { center.config.ante_scaling } end
	return nil
end

local generate_card_ui_ref = generate_card_ui
function generate_card_ui(_c, full_UI_table, specific_vars, card_type, badges, hide_desc, main_start, main_end, card)
	if card and card.mp_cocktail_select then
		_c = G.P_CENTERS[card.mp_cocktail_select]
		if _c.key == "b_challenge" then _c = setmetatable({ key = "b_mp_cocktail_challenge" }, { __index = _c }) end
		-- A modded deck's generate_ui fills its own description. For a base-game deck the base call
		-- reads _c.vars if it draws a Back at all (older Steamodded does not), so draw it here only when
		-- it drew nothing. The shared center stays as is.
		local base_deck = type(_c.generate_ui) ~= "function"
		local vars = base_deck and base_deck_vars(_c) or nil
		local ret = generate_card_ui_ref(
			base_deck and setmetatable({ vars = vars }, { __index = _c }) or _c,
			full_UI_table,
			specific_vars,
			"Back",
			badges,
			hide_desc,
			main_start,
			main_end,
			card
		)
		local extra = (main_start and 1 or 0) + (main_end and 1 or 0)
		if base_deck and not hide_desc and ret and ret.main and #ret.main <= extra then
			localize({ type = "descriptions", key = _c.key, set = "Back", nodes = ret.main, vars = vars })
		end
		return ret
	end
	return generate_card_ui_ref(
		_c,
		full_UI_table,
		specific_vars,
		card_type,
		badges,
		hide_desc,
		main_start,
		main_end,
		card
	)
end

local can_highlight_ref = CardArea.can_highlight
function CardArea:can_highlight(card)
	if card.mp_cocktail_select then return true end
	return can_highlight_ref(self, card)
end

local highlight_ref = Card.highlight
function Card:highlight(is_highlighted)
	if self.mp_cocktail_select then
		local shift = G.CONTROLLER.held_keys["lshift"] or G.CONTROLLER.held_keys["rshift"]
		if shift and self.mp_cocktail_forced then
			is_highlighted = false
			self.mp_cocktail_forced = false
		elseif self.mp_cocktail_forced then
			is_highlighted = true
			self.mp_cocktail_forced = false
		elseif shift then
			is_highlighted = true
			if PVP.cocktail_get_forced_num() < 3 then
				self.mp_cocktail_forced = true
				play_sound("foil1", 1.5, 0.3)
			else
				play_sound("timpani", 0.9, 0.7)
				play_sound("timpani", 1.2, 0.7)
			end
		end
		PVP.cocktail_cfg_edit(self.mp_cocktail_forced and 2 or is_highlighted, self.mp_cocktail_select)
	end
	return highlight_ref(self, is_highlighted)
end

local r_cursor_press_ref = Controller.queue_R_cursor_press
function Controller:queue_R_cursor_press(x, y)
	local ret = r_cursor_press_ref(self, x, y)
	if G.cocktail_select and G.cocktail_select[1].cards then -- bruh
		local highlight = true
		for i = 1, #G.cocktail_select do
			for j = 1, #G.cocktail_select[i].cards do
				if G.cocktail_select[i].cards[j].highlighted then
					highlight = false
					break
				end
			end
			if not highlight then break end
		end
		for i = 1, #G.cocktail_select do
			for j = 1, #G.cocktail_select[i].cards do
				G.cocktail_select[i].cards[j].highlighted = highlight
				G.cocktail_select[i].cards[j].mp_cocktail_forced = false
			end
		end
		if highlight then
			play_sound("cardSlide1")
		else
			play_sound("cardSlide2", nil, 0.3)
		end
		PVP.cocktail_cfg_edit(highlight)
	end
	return ret
end

-- kill me
G.E_MANAGER:add_event(Event({
	func = function()
		local decks = PVP.get_cocktail_decks()
		local cfg = PVP.config
		if (not cfg.cocktail) or #decks + 1 ~= #cfg.cocktail then
			local string = ""
			for i = 1, #decks do
				string = string .. "1"
			end
			string = string .. "H"
			cfg.cocktail = string
		end
		SMODS.save_mod_config(PVP)
		return true
	end,
}))

function PVP.cocktail_cfg_edit(bool, deck) -- strings are easier to send, and it's just ones and zeroes
	local decks = PVP.get_cocktail_decks()
	local cfg = PVP.config
	local num = (bool == 2) and "2" or (bool and "1" or "0")
	if not deck then
		local string = ""
		for i = 1, #decks do
			string = string .. num
		end
		local show = PVP.cocktail_cfg_readpos("show")
		string = string .. show
		cfg.cocktail = string
	else
		local function replace(str, pos, d)
			return str:sub(1, pos - 1) .. d .. str:sub(pos + 1)
		end
		for i, v in ipairs(decks) do
			if v == deck then
				cfg.cocktail = replace(cfg.cocktail, i, num)
				break
			end
		end
		if deck == "show" then cfg.cocktail = replace(cfg.cocktail, #cfg.cocktail, bool and "S" or "H") end
	end
	PVP.LOBBY.config.cocktail = cfg.cocktail
	SMODS.save_mod_config(PVP)
end

function PVP.cocktail_cfg_readpos(pos, construct)
	local cfg = construct and PVP.cocktail_cfg_get() or PVP.config.cocktail
	if pos == "show" then pos = #cfg end
	return cfg:sub(pos, pos)
end

function PVP.cocktail_cfg_get()
	if PVP.LOBBY.code and PVP.LOBBY.deck and PVP.LOBBY.deck.cocktail then
		local cfg = PVP.LOBBY.deck.cocktail
		-- Matchmaking has no custom selection. Use the same default pool on
		-- every client, not each player's saved single-player preferences.
		if cfg == "" then return string.rep("1", #PVP.get_cocktail_decks()) .. "H" end
		return cfg
	else
		return PVP.config.cocktail
	end
end

function PVP.cocktail_check_edited()
	local str = PVP.cocktail_cfg_get()
	for i = 1, #str - 1 do
		if string.sub(str, i, i) ~= "1" then return true end
	end
	if string.sub(str, #str, #str) ~= "H" then return true end
	return false
end

function PVP.cocktail_get_forced_num()
	local str = PVP.config.cocktail
	local c = 0
	for i = 1, #str - 1 do
		if string.sub(str, i, i) == "2" then c = c + 1 end
	end
	return c
end

-- The mix of the Draft tile being hovered (its stake chip hovers for it), if
-- it has one of its own (pvp_api/actions/run_lifecycle.lua decorate_tile).
local function hovered_tile_mix()
	local hovering = G.CONTROLLER and G.CONTROLLER.hovering
	local target = hovering and hovering.target
	if not target then return nil end
	if target.mp_cocktail_mix then return target.mp_cocktail_mix end
	local major = target.role and target.role.major
	return major and major.mp_cocktail_mix or nil
end

local localize_ref = localize
function localize(args, misc_cat)
	if args and type(args) == "table" and args.key then
		local key = args.key or args.node and args.node.config.center.key or "NULL"
		-- A lobby's Cocktail: its own name, and its decks' names as the description.
		-- A Draft tile with its own mix shows that one.
		local recipe = key == "b_mp_cocktail" and (hovered_tile_mix() or PVP.cocktail_recipe())
		if recipe and args.type == "name_text" and recipe.name then return recipe.name end
		if recipe and args.type == "descriptions" then
			local mix = {}
			for k, v in pairs(args) do
				mix[k] = v
			end
			local decks, challenge = PVP.split_cocktail_recipe(recipe)
			mix.key = "b_mp_cocktail_recipe"
			mix.vars = {}
			for i = 1, 3 do
				local deck = decks[i]
				mix.vars[i] = deck and localize({ type = "name_text", set = "Back", key = deck }) or ""
			end
			-- A challenge heads the list (the decks build on it).
			if challenge then
				mix.key = "b_mp_cocktail_recipe_challenge"
				table.insert(mix.vars, 1, localize_ref(challenge, "challenge_names"))
			end
			return localize_ref(mix, misc_cat)
		end
		local ret = localize_ref(args, misc_cat)
		if args.type == "name_text" and key == "b_mp_cocktail" then
			if PVP.cocktail_check_edited() then return ret .. "*" end
		end
		return ret
	else
		return localize_ref(args, misc_cat)
	end
end

SMODS.Atlas({
	key = "cocktail_deck_stickers",
	path = "deck_stickers.png",
	px = 71,
	py = 95,
})

SMODS.DrawStep({
	key = "back_cocktail",
	order = 11,
	func = function(self)
		if G.STAGE == G.STAGES.RUN and G.GAME and G.GAME.modifiers and G.GAME.modifiers.mp_cocktail_sticker then
			if self.area and self.area.config.type == "deck" then
				-- A challenge's badge comes first (the decks build on it).
				local badges = {}
				if G.GAME.modifiers.mp_cocktail_challenge then badges[1] = "b_challenge" end
				for _, v in ipairs(G.GAME.modifiers.mp_cocktail_sticker) do
					badges[#badges + 1] = v
				end
				for i, v in ipairs(badges) do
					local num = math.min(i, 3)
					local key = "mp_cocktail_" .. v .. num
					if not G.shared_stickers[key] then
						G.shared_stickers[key] = Sprite(
							0,
							0,
							G.CARD_W,
							G.CARD_H,
							G.ASSET_ATLAS["mp_cocktail_deck_stickers"],
							{ x = sticker_x_pos[v] or 0, y = num - 1 }
						)
					end
					G.shared_stickers[key].role.draw_major = self
					local sticker_offset = self.sticker_offset or {}
					G.shared_stickers[key]:draw_shader(
						"dissolve",
						nil,
						nil,
						true,
						self.children.center,
						nil,
						self.sticker_rotation,
						sticker_offset.x,
						sticker_offset.y
					)
				end
			end
		end
	end,
	conditions = { vortex = false, facing = "back" },
})
