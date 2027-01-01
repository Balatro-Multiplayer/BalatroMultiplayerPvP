-- A private Head-to-Head lobby opens on Expanded. Switch ruleset, then change
-- format while the guest is ready; both players must start the new game.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

-- The banner plate with this id, from whichever UIBox holds the lobby view.
local function plate(id)
	for _, box in ipairs(G.I.UIBOX or {}) do
		local element = box.get_UIE_by_ID and box:get_UIE_by_ID(id)
		if element then
			return element
		end
	end
end

-- Hovers a plate, screenshots its tooltip next frame, then lets go.
local function hover_shot(id, name)
	return {
		{
			run = function(S)
				local element = plate(id)
				S.check(element ~= nil and element.config.on_demand_tooltip ~= nil, P.role .. " " .. id .. " has a tooltip")
				if element then
					element:hover()
				end
			end,
			wait = 0.5,
		},
		{
			run = function()
				P.screenshot(name)
			end,
			wait = 0.5,
		},
		{
			run = function()
				local element = plate(id)
				if element then
					element:stop_hover()
				end
			end,
			wait = 0.3,
		},
	}
end

local function parts()
	local lobby = MPAPI.get_current_lobby()
	local queue_mode = lobby and (lobby:get_metadata() or {}).queue_mode
	return PVP.lobby_mode_parts(queue_mode, PVP.LOBBY.config.ruleset)
end

return P.steps(
	P.connect(),
	{
		-- Open the PvP menu as the player's click would, so the lobby page shows on join.
		run = function()
			MPAPI._internal.activate_mod(PVP.id)
		end,
		wait = 1,
	},
	P.lobby("pvp_nemesis"),
	{
		wait = 1.5,
		run = function(S)
			S.check(PVP.LOBBY.config.ruleset == PVP.RulesetKey.EXPANDED, P.role .. " lobby is on Expanded, got " .. tostring(PVP.LOBBY.config.ruleset))
			local p = parts()
			S.check(#p == 2 and p[1].name_key == "k_pvp_gamemode_nemesis", P.role .. " banner names Head-to-Head")
			P.screenshot("expanded")
		end,
	},
	{ wait = 0.5 },
	hover_shot("pvp_lobby_mode_gamemode", "hover_gamemode"),
	hover_shot("pvp_lobby_mode_ruleset", "hover_ruleset"),
	P.sync("shot1"),
	{
		run = function()
			plate("pvp_lobby_mode_ruleset"):click()
		end,
		wait = 0.5,
	},
	{
		run = function(S)
			local vanilla = G.OVERLAY_MENU:get_UIE_by_ID("mp_pvp_pick_ruleset_mp_vanilla")
			S.check((vanilla.config.button ~= nil) == (P.role == "host"), "only the host can select Vanilla")
			P.screenshot("ruleset_picker")
			if P.role == "host" then
				vanilla:click()
			else
				G.OVERLAY_MENU:get_UIE_by_ID("overlay_menu_back_button"):click()
			end
			S.check(not G.OVERLAY_MENU, "returned directly to lobby")
		end,
	},
	{
		until_ = function()
			return PVP.LOBBY.config.ruleset == PVP.RulesetKey.VANILLA
		end,
		timeout = 15,
		wait = 1.5,
		run = function(S)
			local p = parts()
			S.check(p[2] and p[2].ruleset_key == PVP.RulesetKey.VANILLA, P.role .. " banner follows the change to Vanilla")
			P.screenshot("vanilla")
		end,
	},
	P.sync("vanilla"),
	P.only("guest", {
		run = function()
			G.FUNCS.mp_pvp_toggle_ready()
		end,
	}),
	P.only("host", {
		until_ = function() return PVP.can_start_private_game(MPAPI.get_current_lobby()) end,
		timeout = 15,
		run = function()
			plate("pvp_lobby_mode_gamemode"):click()
		end,
		wait = 0.5,
	}),
	P.only("host", {
		run = function(S)
			P.screenshot("mode_picker")
			G.OVERLAY_MENU:get_UIE_by_ID("mp_pvp_pick_pvp_teams"):click()
			S.check(not G.OVERLAY_MENU, "host switches to Teams and returns directly to lobby")
		end,
	}),
	{
		until_ = function()
			return MPAPI.get_current_lobby():get_metadata().queue_mode == "pvp_teams"
		end,
		timeout = 15,
		run = function(S)
			local lobby = MPAPI.get_current_lobby()
			S.check(lobby.code == P.get("lobby"), P.role .. " kept the lobby code")
			S.check(not PVP.lobby.local_ready and not PVP.can_start_private_game(lobby), "ready reset")
			S.check(PVP.LOBBY.config.team_based and not PVP.LOBBY.config.nemesis_pairing, "Teams active")
			local p = parts()
			S.check(p[1].name_key == "k_pvp_gamemode_teams" and p[2].ruleset_key == PVP.RulesetKey.VANILLA,
				P.role .. " banner shows Teams / Vanilla")
		end,
	},
	P.sync("teams"),
	P.start(),
	P.reach_blind_select(),
	{
		run = function(S)
			S.check(PVP.LOBBY.team_id == "A" or PVP.LOBBY.team_id == "B", P.role .. " started with a team")
		end,
	},
	P.sync("done"),
	P.snapshot("teams_started")
)
