-- luajit tests/unit/more_negatives_test.lua
local active = false
MPAPI = { Layer = function() end }
PVP = { is_layer_active = function(name) return active and name == "more_negatives" end }
local negative = { weight = 3, get_weight = function(self) return self.weight end }
G = { P_CENTERS = { e_negative = negative } }
local calls = 0
function poll_edition(key)
	calls = calls + 1
	if key == "edierror1" then error("poll failed") end
	assert(negative.weight == 3)
	return negative:get_weight()
end
dofile("layers/shop_mutators.lua")

assert(poll_edition("edisho1") == 3)
active = true
assert(poll_edition("edisho1") == 9)
assert(poll_edition("ediJoker1sho2_sticker") == 9)
assert(calls == 3, "extra edition roll")
assert(poll_edition("standard_edition1", 2, true) == 3)
assert(poll_edition("edition_generic") == 3)
assert(poll_edition("edi1", nil, true) == 3)
assert(poll_edition("edi1", nil, false, true) == 3)
assert(poll_edition("edi1", nil, false, false, { "e_negative" }) == 3)
assert(not pcall(poll_edition, "edierror1"))
assert(negative:get_weight() == 3)
print("ALL PASS")
