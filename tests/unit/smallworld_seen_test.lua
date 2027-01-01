-- Small World's Seen tab: what gets recorded, and what the counts give away.
-- Run from the repo root: luajit tests/unit/smallworld_seen_test.lua
local active = true
PVP = {
	UI = {},
	is_layer_active = function(key) return active and key == "smallworld" end,
}
MPAPI = { should_exclude_from_pool = function(center) return center.excluded or false end }
CardArea = { emplace = function(self, card) self[#self + 1] = card end }
function create_UIBox_blind_tag(blind)
	-- layers/smallworld.lua replaces a banned tag while the UI is built.
	local tags = G.GAME.round_resets.blind_tags
	if tags[blind] == "tag_banned" then tags[blind] = "tag_replacement" end
	return "tag ui"
end
function add_tag() end
function create_tabs(args) return args end
function localize(key) return key end

local function joker(order, rarity, extra)
	local center = { set = "Joker", order = order, rarity = rarity }
	for k, v in pairs(extra or {}) do center[k] = v end
	return center
end
G = {
	STAGE = 1,
	STAGES = { RUN = 1, MAIN_MENU = 2 },
	UIDEF = { used_vouchers = function() end },
	P_CENTERS = {
		j_a = joker(1, 1),
		j_b = joker(2, 1),
		j_banned = joker(3, 1),
		j_excluded = joker(4, 1, { excluded = true }),
		j_hidden = joker(5, 1, { hidden = true }),
		j_cavendish = joker(6, 1),
		j_rare = joker(7, 3),
		j_legendary = joker(8, 4),
		c_ankh = { set = "Spectral", order = 1 },
		c_soul = { set = "Spectral", order = 2, hidden = true },
		v_base = { set = "Voucher", order = 1 },
		v_upgrade = { set = "Voucher", order = 2, requires = { "v_base" } },
		v_other = { set = "Voucher", order = 3 },
	},
	P_TAGS = { tag_banned = { order = 1 }, tag_replacement = { order = 2 }, tag_other = { order = 3, requires = "j_a" } },
}
for _, name in ipairs({ "shop_jokers", "shop_vouchers", "shop_booster", "pack_cards", "jokers", "consumeables" }) do
	G[name] = {}
end
local function reset()
	G.GAME = {
		banned_keys = { j_banned = true, j_legendary = true, tag_banned = true },
		used_vouchers = {},
		round_resets = { blind_tags = { Small = "tag_banned" } },
	}
end
reset()
dofile("ui/smallworld_seen.lua")
local S = PVP.UI.smallworld_seen

local function card(key) return { config = { center = { key = key } } } end
local function check(name, def, keys, counts)
	local pool = S.pool(def)
	local got = {}
	for i, entry in ipairs(pool.seen) do got[i] = entry.key end
	local text = table.concat(got, ",")
	assert(text == keys, name .. ": saw " .. text)
	local got_counts = pool.count .. "/" .. pool.total
	assert(got_counts == counts, name .. ": counted " .. got_counts)
end
local common = { set = "Joker", rarity = 1 }

check("nothing seen, and Cavendish stays out of the total", common, "", "0/2")
CardArea.emplace({}, card("j_a"))
check("other card areas are not recorded", common, "", "0/2")
CardArea.emplace(G.shop_jokers, card("j_b"))
CardArea.emplace(G.pack_cards, card("j_a"))
CardArea.emplace(G.jokers, card("j_a"))
check("shop and pack cards, once each, in collection order", common, "j_a,j_b", "2/2")
check("other rarities are separate", { set = "Joker", rarity = 3 }, "", "0/1")
CardArea.emplace(G.shop_jokers, card("j_cavendish"))
check("Cavendish is listed but not counted", common, "j_a,j_b,j_cavendish", "2/2")

local voucher = { set = "Voucher" }
check("vouchers are counted by base voucher", voucher, "", "0/2")
assert(S.pool(voucher).slots == 3, "the row leaves room for upgrades")
G.GAME.used_vouchers.v_base = true
check("vouchers granted by a deck", voucher, "v_base", "1/2")
CardArea.emplace(G.shop_vouchers, card("v_upgrade"))
check("upgrades are listed but not counted", voucher, "v_base,v_upgrade", "1/2")

CardArea.emplace(G.pack_cards, card("c_soul"))
check("The Soul is left out", { set = "Spectral" }, "", "0/1")

local legendary = { set = "Joker", rarity = 4 }
assert(S.pool(legendary).slots == 0, "a fully banned pool has no row")
CardArea.emplace(G.jokers, card("j_banned"))
check("a banned card that shows up anyway is listed, not counted", common, "j_a,j_b,j_banned,j_cavendish", "2/2")

assert(create_UIBox_blind_tag("Small") == "tag ui")
check("skip tag after Small World replaced it", { set = "Tag" }, "tag_replacement", "1/2")
add_tag({ key = "tag_other" })
check("gained tag", { set = "Tag" }, "tag_replacement,tag_other", "2/2")

local function tab_labels()
	local args = { tabs = { { label = "vouchers", tab_definition_function = G.UIDEF.used_vouchers }, { label = "stake" } } }
	local labels = {}
	for i, tab in ipairs(create_tabs(args).tabs) do labels[i] = tab.label end
	return table.concat(labels, ",")
end
assert(tab_labels() == "vouchers,b_pvp_smallworld_seen,stake")
assert(#create_tabs({ tabs = { { label = "other" } } }).tabs == 1)
active = false
assert(tab_labels() == "vouchers,stake")
reset()
CardArea.emplace(G.shop_jokers, card("j_a"))
assert(G.GAME.mp_smallworld_seen == nil, "other rulesets record nothing")
print("Small World seen tests passed")
