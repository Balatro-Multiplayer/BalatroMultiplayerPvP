MPAPI.Layer("bigger_shop", {
	calculate = PVP.on_run_start("bigger_shop", function()
		change_shop_size(1)
	end),
})
