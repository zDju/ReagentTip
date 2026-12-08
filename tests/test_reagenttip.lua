-- Test for ReagentTip outside the game: luajit tests/test_reagenttip.lua <OneForAll folder>
-- Loads OneForAll's recipe files (read only), builds a stand-in OneForAll_API like its UI/Plugins.lua,
-- stands in for the game's tooltip and profession API, and prints the tooltip lines for a few items.
local OFA = assert(arg[1], "usage: luajit test_reagenttip.lua <path to AddOns/OneForAll>")
local HERE = (arg[0]:match("^(.*)/") or ".") .. "/.."
local fails = 0
local function check(cond, what) if cond then print("  ok   " .. what) else fails = fails + 1; print("  FAIL " .. what) end end

-- OneForAll data -> stand-in API (same fields as UI/Plugins.lua's recipe())
local FLT = {}
for _, f in ipairs({ "Alchemy", "Tailoring", "Blacksmithing", "Leatherworking", "Engineering", "Enchanting", "Cooking", "FirstAid" }) do
  assert(loadfile(OFA .. "/Data/Professions/" .. f .. ".lua"))("OneForAll", FLT)
end
local function recipe(prof, r)
  local reagents = {}
  for i, x in ipairs(r.r or {}) do reagents[i] = { itemID = x[1], count = x[2], name = x[3] } end
  return { profession = prof, spellID = r.s, name = r.n, itemID = r.i, count = r.c or 1, quality = r.q, category = r.cat,
    learnedAt = r.req, yellow = r.y, green = r.g, grey = r.gr, reagents = reagents, recipeItemID = r.ri,
    recipeItemName = r.rn, knownFromStart = r.start and true or false }
end
OneForAll_API = { version = 1, GetVersion = function() return "test" end,
  GetProfessions = function() local o = {} for p in pairs(FLT.PROFESSION_RECIPES) do o[#o + 1] = p end table.sort(o) return o end,
  GetRecipes = function(p) local l = FLT.PROFESSION_RECIPES[p]; if not l then return nil end
    local o = {} for i, r in ipairs(l) do o[i] = recipe(p, r) end return o end }

-- find IDs by name in the data
local function itemByName(name)
  for _, list in pairs(FLT.PROFESSION_RECIPES) do for _, r in ipairs(list) do
    if r.n == name and r.i then return r.i, r.s end
    for _, x in ipairs(r.r or {}) do if x[3] == name then return x[1] end end
  end end
end

-- the game
local events, handler, postCall = {}, nil, nil
local shift, combat = false, false
local profsNow = { { "Alchemy", 260, 171 }, { "Herbalism", 240, 182 }, { "Cooking", 294, 185 } }
function CreateFrame() return { RegisterEvent = function(_, e) events[e] = true end, SetScript = function(_, _, f) handler = f end } end
function InCombatLockdown() return combat end
function IsShiftKeyDown() return shift end
function GetItemInfo() return nil end
function IsPlayerSpell() return false end
function time() return 0 end
function GetProfessions() local o = {} for i = 1, #profsNow do o[i] = i end return o[1], o[2], nil, nil, o[3] end
function GetProfessionInfo(i) local p = profsNow[i]; return p[1], nil, p[2], 300, 0, 0, p[3] end
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(_, f) postCall = f end }
SlashCmdList = {}
local printed = {}
function print(s) printed[#printed + 1] = s; io.write("  > ", (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), "\n") end
local learned = {}
C_TradeSkillUI = { GetAllRecipeIDs = function() local o = {} for id in pairs(learned) do o[#o + 1] = id end return o end,
  GetRecipeInfo = function(id) return { learned = learned[id] } end }
C_Timer = { After = function(_, f) f() end }

local function newTip()
  local t = { lines = {} }
  function t:AddLine(s) self.lines[#self.lines + 1] = s end
  function t:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. "   ||   " .. r end
  function t:IsShown() return true end
  return t
end
GameTooltip = newTip(); ItemRefTooltip = newTip()

local function plain(s) return (s:gsub("|T.-|t", "[v]"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function hover(name, id)
  GameTooltip.lines = {}
  postCall(GameTooltip, { id = id })
  print("--- " .. name .. " (" .. tostring(id) .. ")" .. (shift and " +Shift" or ""))
  for _, l in ipairs(GameTooltip.lines) do io.write("    ", plain(l), "\n") end
  return GameTooltip.lines
end

-- load the addon
local f = assert(loadfile(HERE .. "/ReagentTip/ReagentTip.lua"))
f("ReagentTip", {})
handler(nil, "ADDON_LOADED", "ReagentTip")
handler(nil, "PLAYER_LOGIN")
check(postCall ~= nil, "tooltip hook registered")
check(SlashCmdList.REAGENTTIP ~= nil, "slash command registered")

local sungrass = itemByName("Sungrass")
local spices = itemByName("Mild Spices")
local linen = itemByName("Linen Cloth")
local smp, smpSpell = itemByName("Superior Mana Potion") -- Alchemy 260 (Greater Healing Potion is First Aid in Forever)
local egg = itemByName("Small Egg")
print("IDs: Sungrass " .. tostring(sungrass) .. ", Mild Spices " .. tostring(spices) .. ", Linen Cloth " .. tostring(linen)
  .. ", Superior Mana Potion " .. tostring(smp) .. ", Small Egg " .. tostring(egg))

local l = hover("Sungrass", sungrass)
check(#l > 0 and plain(l[2] or ""):find("^Alchemy %- %d+ recipes$"), "Sungrass: Alchemy header, without the character's skill")
check(not plain(table.concat(l, "\n")):find("you %d"), "Sungrass: no \"you <skill>\" anywhere")
check(#l <= 12, "Sungrass: short without Shift (" .. #l .. " lines)")

l = hover("Mild Spices", spices)
local txt = table.concat(l, "\n")
check(plain(txt):find("Skywall Souffle") == nil, "Mild Spices: 26 grey recipes, the lowest (Skywall Souffle) left out")
check(plain(txt):find("Cooking %- 26 recipes\n") and select(2, plain(txt):gsub("   ||   ", "")) == 5, "Mild Spices: Cooking with 5 grey recipes")

shift = true
l = hover("Mild Spices", spices)
check(plain(table.concat(l, "\n")):find("%+%d+ more"), "Mild Spices +Shift: +N more line")
l = hover("Small Egg", egg)
check(plain(table.concat(l, "\n")):find("Skywall Souffle   ||   %+ Mild Spices  1x"), "Small Egg +Shift: Skywall Souffle with Mild Spices, 1 egg (Dec 1 hotfix)")
shift = false

l = hover("Linen Cloth", linen)
txt = plain(table.concat(l, "\n"))
check(txt:find("\nRecipes: Blacksmithing 3, Engineering 8, First Aid 2, Tailoring 1 %(hold Shift%)") and not txt:find("Also"),
  "Linen Cloth: professions you do not have in one \"Recipes:\" line, no \"Also\" with nothing above")

-- one grey recipe of your profession is shown (Cooking 294)
l = hover("Simple Wood", itemByName("Simple Wood"))
txt = plain(table.concat(l, "\n"))
check(txt:find("Cooking %- 1 recipe\n%s+1 Basic Campfire Kit"), "Simple Wood: grey Basic Campfire Kit shown")

-- known recipe: the window scan sets the check mark
l = hover("Superior Mana Potion (crafted), not known", smp)
check(not plain(table.concat(l, "\n")):find("%[v%]"), "Superior Mana Potion: no check mark before the scan")
learned[smpSpell] = true
handler(nil, "TRADE_SKILL_SHOW")
l = hover("Superior Mana Potion (crafted)", smp)
txt = plain(table.concat(l, "\n"))
check(txt:find("\nCrafted with Alchemy 260 %[v%]\n%s+Reagents: 2x Sungrass, 2x Blindweed, 1x Crystal Vial"),
  "Superior Mana Potion: \"Crafted with\", check mark after window scan, reagents")

combat = true
check(#hover("Sungrass in combat", sungrass) == 0, "nothing in combat")
combat = false

check(#hover("an item no recipe uses", 6948) == 0, "Hearthstone: nothing")
check(#hover("nil id", nil) == 0, "nil id: nothing")

SlashCmdList.REAGENTTIP("all")
l = hover("Linen Cloth, /rtip all", linen)
txt = plain(table.concat(l, "\n"))
check(txt:find("Blacksmithing %-") and txt:find("Also: First Aid 2, Tailoring 1"), "/rtip all: other professions shown, the rest named")
SlashCmdList.REAGENTTIP("all")
SlashCmdList.REAGENTTIP("off")
check(#hover("Sungrass, off", sungrass) == 0, "/rtip off: nothing")
SlashCmdList.REAGENTTIP("on")
SlashCmdList.REAGENTTIP("status")

-- a recipe above the character's skill gets no check mark, even when the window said learned
local high
for _, r in ipairs(FLT.PROFESSION_RECIPES.Alchemy) do
  if r.req and r.req > 260 and r.i and r.s then high = r; break end
end
learned[high.s] = true
handler(nil, "TRADE_SKILL_SHOW")
l = hover(high.n .. " (crafted, Alchemy " .. high.req .. ", learned = true at skill 260)", high.i)
txt = plain(table.concat(l, "\n"))
check(txt:find("Alchemy " .. high.req) and not txt:find("%[v%]"), high.n .. ": no check mark above the character's skill")

-- early after login GetProfessions can be empty: that must not stick
local savedProfs = profsNow
profsNow = {}
f("ReagentTip", {})
handler(nil, "ADDON_LOADED", "ReagentTip"); handler(nil, "PLAYER_LOGIN")
l = hover("Sungrass, professions not there yet", sungrass)
check(plain(table.concat(l, "\n")):find("Recipes: Alchemy"), "Sungrass, no professions yet: Recipes line")
profsNow = savedProfs
l = hover("Sungrass, professions there now (no skill event)", sungrass)
check(plain(l[2] or ""):find("^Alchemy %- %d+ recipes$"), "Sungrass: professions read again once they are there")

-- no room for one of your professions and others you do not have: still one "Also" line
profsNow = { { "Alchemy", 260, 171 }, { "Cooking", 294, 185 }, { "First Aid", 150, 129 } }
handler(nil, "SKILL_LINES_CHANGED")
l = hover("Sungrass, with First Aid too", sungrass)
txt = plain(table.concat(l, "\n"))
check(select(2, txt:gsub("Also:", "")) == 1 and txt:find("Also: First Aid 1, Enchanting 1 %(hold Shift%)"), "Sungrass: one Also line")
profsNow = savedProfs
handler(nil, "SKILL_LINES_CHANGED")

-- without OneForAll
OneForAll_API = nil
f("ReagentTip", {})
handler(nil, "ADDON_LOADED", "ReagentTip"); handler(nil, "PLAYER_LOGIN")
check(#hover("Sungrass, no OneForAll", sungrass) == 0, "without OneForAll: nothing, no error")

print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
