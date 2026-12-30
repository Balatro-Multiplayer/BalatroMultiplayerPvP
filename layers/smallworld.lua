MPAPI.Layer("smallworld", {
	calculate = PVP.on_run_start("smallworld", function()
		-- Smallerworld culls the survivors of the first pass a second time.
		local requires = {}
		for pass = 1, PVP.smallerworld() and 2 or 1 do
			local tables = {}
			for k, v in pairs(G.P_CENTERS) do
				if
					v.set
					and not G.GAME.banned_keys[k]
					and not (v.requires or v.hidden)
					and k ~= "j_cavendish"
					and not MPAPI.should_exclude_from_pool(v)
				then
					local index = v.set .. (v.rarity or "")
					tables[index] = tables[index] or {}
					local t = tables[index]
					t[#t + 1] = k
				end
				if pass == 1 and v.set == "Voucher" and v.requires then requires[#requires + 1] = k end
			end
			for k, v in pairs(G.P_TAGS) do -- tag exemption
				if not G.GAME.banned_keys[k] and not MPAPI.should_exclude_from_pool(v) then
					tables["Tag"] = tables["Tag"] or {}
					local t = tables["Tag"]
					t[#t + 1] = k
				end
			end
			for k, v in pairs(tables) do
				if k ~= "Back" and k ~= "Edition" and k ~= "Enhanced" and k ~= "Default" then
					table.sort(v)
					pseudoshuffle(v, pseudoseed(k .. "_mp_smallworld" .. (pass > 1 and pass or "")))
					local threshold = math.floor(0.5 + (#v * 0.75))
					local ii = 1
					if k == "Voucher" then ii = ii + 1 end
					for i, vv in ipairs(v) do
						if ii <= threshold then
							G.GAME.banned_keys[vv] = true
							ii = ii + 1
						else
							break
						end
					end
				end
			end
		end
		-- below bans shouldn't matter (except for blank placeholder) but whatever
		for i, v in ipairs(requires) do
			if G.GAME.banned_keys[G.P_CENTERS[v].requires[1]] then G.GAME.banned_keys[v] = true end
		end
		if G.GAME.banned_keys["j_gros_michel"] then G.GAME.banned_keys["j_cavendish"] = true end
	end),
})

local start_run_ref = Game.start_run
function Game:start_run(args)
	local result = start_run_ref(self, args)
	if (args and args.savetext) or not PVP.is_layer_active("smallworld") then return result end

	-- The first shop's vouchers were selected before MPAPI applied Small World's random bans.
	local offers = self.GAME.current_round.voucher
	local count = #offers
	for i = count, 1, -1 do
		local key = offers[i]
		if self.GAME.banned_keys[key] then
			offers.spawn[key] = nil
			table.remove(offers, i)
		end
	end
	if #offers < count then self.GAME.current_round.voucher = SMODS.get_next_vouchers(offers) end
	return result
end

local showman_ref = SMODS.showman
function SMODS.showman(card_key)
	if PVP.is_layer_active("smallworld") then return true end
	return showman_ref(card_key)
end

-- replace banned tags
local tag_init_ref = Tag.init
function Tag:init(_tag, for_collection, _blind_type)
	local orbital = false
	local old = G.orbital_hand -- i think this is always nil here but just to be safe
	if PVP.is_layer_active("smallworld") and not for_collection then
		local blind_tags = _blind_type and G.GAME.round_resets.blind_tags
		local is_blind_tag = blind_tags and blind_tags[_blind_type] == _tag
		if G.GAME.banned_keys[_tag] and (not G.OVERLAY_MENU or is_blind_tag) then
			local a = G.GAME.round_resets.ante

			if PVP.should_use_the_order() then G.GAME.round_resets.ante = 10 end

			_tag = get_next_tag_key("replace")
			if is_blind_tag then
				-- Share the replacement between blind select and the Blinds tab;
				-- rebuilding either UI must not reroll the reward.
				blind_tags[_blind_type] = _tag
			end
			-- Blind rewards already have a stable hand in orbital_choices.
			if _tag == "tag_orbital" and not _blind_type then orbital = true end

			G.GAME.round_resets.ante = a
		end
	end
	if orbital then G.orbital_hand = pseudorandom_element(PVP.sorted_hand_list(), pseudoseed("orbital_replace")) end
	tag_init_ref(self, _tag, for_collection, _blind_type)
	G.orbital_hand = old
end

local apply_to_run_ref = Back.apply_to_run
function Back:apply_to_run()
	if PVP.is_layer_active("smallworld") then PVP.apply_fake_back_vouchers(self) end
	return apply_to_run_ref(self)
end

function PVP.apply_fake_back_vouchers(back)
	local vouchers = {}
	if back.effect.config.voucher then vouchers = { back.effect.config.voucher } end
	if back.effect.config.vouchers or #vouchers > 0 then
		vouchers = back.effect.config.vouchers or vouchers
		local fake_back = { effect = { config = { vouchers = copy_table(vouchers) } } }
		fake_back.effect.center = G.P_CENTERS["b_red"]
		fake_back.name = "FAKE"
		back.effect.config.vouchers = nil
		back.effect.config.voucher = nil
		G.E_MANAGER:add_event(Event({
			func = function()
				for i, v in ipairs(fake_back.effect.config.vouchers) do
					local voucher = v
					if G.GAME.banned_keys[v] or G.GAME.used_vouchers[v] then voucher = get_next_voucher_key() end
					G.GAME.used_vouchers[voucher] = true
					fake_back.effect.config.vouchers[i] = voucher
				end
				G.GAME.current_round.voucher = SMODS.get_next_vouchers() -- the extreme jank doesn't matter as long as it's synced ig
				apply_to_run_ref(fake_back)
				return true
			end,
		}))
	end
end

-- Small World rerolls banned deck grants. An explicitly selected starting
-- inventory still grants its named cards, even when excluded from the pool.
local function starting_joker(key)
	for _, name in ipairs(MPAPI.active_layer_chain()) do
		local layer = MPAPI.Layers[name]
		for _, spec in ipairs(layer and layer.jokers or {}) do
			if spec.id == key then return true end
		end
	end
	return false
end

local add_joker_ref = add_joker
function add_joker(joker, edition, silent, eternal)
	if PVP.is_layer_active("smallworld") and G.GAME.banned_keys[joker] and not starting_joker(joker) then
		local _pool = nil
		local _pool_key = nil
		local rarities = { [1] = 0, [2] = 0.9, [3] = 1, [4] = 1 }
		if G.P_CENTERS[joker].set == "Joker" then
			_pool, _pool_key = get_current_pool(
				"Joker",
				rarities[G.P_CENTERS[joker].rarity] or G.P_CENTERS[joker].rarity,
				G.P_CENTERS[joker].rarity == 4 and true or false
			)
		else
			_pool, _pool_key = get_current_pool(G.P_CENTERS[joker].set, nil)
		end
		-- Eeeee can freeze The Order's repeated roll on an unavailable
		-- entry forever. Roll once among eligible replacements instead.
		if G.GAME.modifiers.mp_eeeee then
			local eligible = {}
			for _, key in ipairs(_pool) do
				if key ~= "UNAVAILABLE" then eligible[#eligible + 1] = key end
			end
			if #eligible == 0 then return add_joker_ref(joker, edition, silent, eternal) end
			_pool = eligible
		end
		local it = 1
		local center = "UNAVAILABLE"
		while center == "UNAVAILABLE" do
			it = it + 1
			center = pseudorandom_element(
				_pool,
				pseudoseed(_pool_key .. (PVP.should_use_the_order() and "" or ("_resample" .. it)))
			)
		end
		joker = center
	end
	return add_joker_ref(joker, edition, silent, eternal)
end

local card_apply_to_run_ref = Card.apply_to_run
function Card:apply_to_run(center)
	if PVP.is_layer_active("smallworld") then
		if not self and center and G.GAME.banned_keys[center.key] then
			G.GAME.used_vouchers[center.key] = nil
			center = G.P_CENTERS[get_next_voucher_key()]
			G.GAME.used_vouchers[center.key] = true
		end
	end
	return card_apply_to_run_ref(self, center)
end

-- The private lobby option that applies Small World's bans twice.
function PVP.smallerworld()
	return PVP.LOBBY.config.smallerworld == true
end
