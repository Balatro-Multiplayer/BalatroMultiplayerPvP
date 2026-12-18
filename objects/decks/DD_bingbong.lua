SMODS.Atlas({
	key = "b_bingbong",
	path = "b_bingbong.png",
	px = 71,
	py = 95,
})

-- Bing Bong Deck: the Bing Bong mutator (layers/bingbong.lua) for this run.
SMODS.Back({
	key = "bingbong",
	atlas = "b_bingbong",
	pos = { x = 0, y = 0 },
	config = { vouchers = { "v_magic_trick" } },
	mp_credits = { art = { "Acheros" }, code = { "Acheros" } },
	apply = function(self, back)
		PVP.BingBong.enable()
	end,
})
