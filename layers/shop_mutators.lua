MPAPI.Layer("bigger_shop", {
	calculate = function(self, context)
		if context.apply_bans then
			change_shop_size(1)
		end
	end,
})

MPAPI.Layer("more_negatives", {})

local poll_edition_ref = poll_edition
function poll_edition(key, mod, no_negative, guaranteed, options)
	-- create_card uses "edi" + append + ante; The Order uses "edi" + Joker pool key.
	if
		no_negative
		or guaranteed
		or options
		or type(key) ~= "string"
		or not (key:match("^ediJoker") or key:match("^edi.*%d$"))
		or not PVP.is_layer_active("more_negatives")
	then
		return poll_edition_ref(key, mod, no_negative, guaranteed, options)
	end

	-- SMODS sets the denominator from raw weights before calling get_weight.
	-- Scale only Negative's numerator, keeping the same roll and other edition rates.
	local negative = G.P_CENTERS.e_negative
	local get_weight = negative.get_weight
	negative.get_weight = function(...)
		return 3 * get_weight(...)
	end
	local ok, edition = pcall(poll_edition_ref, key, mod, no_negative, guaranteed, options)
	negative.get_weight = get_weight
	if not ok then error(edition, 0) end
	return edition
end
