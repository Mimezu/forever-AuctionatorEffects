-- lua5.1 tests\test_logic.lua  (run from the addon folder)
dofile("Logic.lua")
local L = AuctionatorEffects.Logic
local fails = 0

local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- SplitEffect
local t, e = L.SplitEffect("sword #magical spells")
eq(t, "sword", "plain term"); eq(e[1], "magical spells", "plain effect")

t, e = L.SplitEffect("#Healing #spirit")
eq(t, "", "effects only"); eq(#e, 2, "two effects"); eq(e[1], "healing", "lowercased"); eq(e[2], "spirit", "second")

t, e = L.SplitEffect("\"Sword of Decay\" #nature;2;;;20;25")
eq(t, "\"Sword of Decay\";2;;;20;25", "advanced term keeps fields"); eq(e[1], "nature", "advanced effect")

t, e = L.SplitEffect("sword;2;#x")
eq(t, "sword;2;#x", "hash outside name untouched"); eq(e, nil, "no effect outside name")

t, e = L.SplitEffect("sword #")
eq(t, "sword", "empty effect stripped"); eq(e, nil, "empty effect ignored")

t, e = L.SplitEffect("sword")
eq(t, "sword", "no hash"); eq(e, nil, "no hash effect")

-- Matches
local tip = {
  "|cff1eff00Fighter Broadsword of the Channeler|r",
  "Main Hand", "Sword",
  "|cff1eff00Equip: Increases damage and healing done by magical spells and effects by up to 19.|r",
}
eq(L.Matches(tip, { "magical spells" }), true, "match")
eq(L.Matches(tip, { "magical spells", "sword" }), true, "match all")
eq(L.Matches(tip, { "magical spells", "nature" }), false, "one missing")
eq(L.Matches({}, { "x" }), false, "empty tooltip")
eq(L.Matches(tip, { "up to 19." }), true, "plain find, no patterns")

-- BuildTerm
eq(L.BuildTerm("sword #magical spells", "Weapons/One-Handed", 20, 25), "sword #magical spells;Weapons/One-Handed;;;20;25", "full term")
eq(L.BuildTerm("sword #x", "", nil, nil), "sword #x", "bare term")
eq(L.BuildTerm("#x", "Armor", 0, 0), "#x;Armor", "zero levels dropped")
t, e = L.SplitEffect(L.BuildTerm("sword #magical spells", "Weapons", 20))
eq(t, "sword;Weapons;;;20", "round trip"); eq(e[1], "magical spells", "round trip effect")

if fails == 0 then print("ok") else os.exit(1) end
