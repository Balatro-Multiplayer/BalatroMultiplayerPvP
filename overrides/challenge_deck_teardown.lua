-- Back:generate_UI — challenge-deck menu teardown crash workaround.
local back_generate_ui_ref = Back.generate_UI
function Back:generate_UI(other, ui_scale, min_dims, challenge)
	local name = other and other.name or self.name
	if not challenge and name == "Challenge Deck" and PVP.LOBBY.code and G.STAGE == G.STAGES.MAIN_MENU then
		-- The lobby's deck select: the picked challenge, or a button to pick one
		-- (overrides/challenge_pick.lua).
		local ret = back_generate_ui_ref(self, other, ui_scale, min_dims, challenge)
		local picked = PVP.cocktail_picked_challenge()
		ret.nodes[1].nodes[1] = UIBox_button({
			button = "mp_pvp_open_challenge_pick",
			label = { picked and localize(picked, "challenge_names") or localize("k_mp_click_to_select") },
			minw = 2.2,
			minh = 1,
			scale = 0.6,
		})
		return ret
	end
	if not challenge and name == "Challenge Deck" and PVP.LOBBY.code then
		challenge = PVP.LOBBY.deck.challenge -- very generous assumption
		local ret = back_generate_ui_ref(self, other, ui_scale, min_dims, challenge)
		-- Exiting the opened challenge menu otherwise crashes on ui teardown; hacky fallback.
		ret.nodes[1].nodes[1].config.button = "exit_overlay_menu"
		return ret
	end
	return back_generate_ui_ref(self, other, ui_scale, min_dims, challenge)
end
