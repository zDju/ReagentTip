-- ReagentTip: recipe info at the bottom of the game's item tooltip (WoW Forever).
--   hover a material     -> which recipes of your professions use it: skill to learn (coloured for your
--                           skill), a check mark when you know it, the other materials and how many you need
--   hover a crafted item -> what it is made from
-- Short by default (5 recipes per profession, 10 lines; grey recipes only when there is room). Hold Shift for the
-- full list and for the professions you do not have.
--
-- Recipe data: OneForAll's public API (OneForAll_API.GetProfessions / GetRecipes, see OneForAll's API.md),
-- read at run time and never copied into this addon, so it is as new as the installed OneForAll.
-- Without OneForAll this addon does nothing.
-- Known recipes: read from the profession window (C_TradeSkillUI) when you open it, kept per character.
-- Nothing is sent anywhere, and nothing is added to tooltips in combat.

local ADDON = ...

local PER_PROF, TOTAL = 5, 10              -- lines per profession / in all, without Shift
local PER_PROF_SHIFT, TOTAL_SHIFT = 15, 30 -- with Shift

local GREY, WHITE = "|cff808080", "|cffffffff"
local RED, ORANGE, YELLOW, GREEN = "|cffff4040", "|cffff8040", "|cffffff00", "|cff40c040"
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
local PREFIX = "|cff40c0ffReagentTip|r: "

-- skill line ID (7th value of GetProfessionInfo) -> OneForAll's profession name
local SKILL_LINE = {
  [171] = "Alchemy", [164] = "Blacksmithing", [185] = "Cooking", [333] = "Enchanting",
  [202] = "Engineering", [129] = "First Aid", [165] = "Leatherworking", [197] = "Tailoring",
}
local PROF_COLOR = {
  Alchemy = "|cff40c0ff", Blacksmithing = "|cffa8bccf", Cooking = "|cffff9a5a", Enchanting = "|cffc080ff",
  Engineering = "|cfff0c040", ["First Aid"] = "|cffff6b6b", Leatherworking = "|cffc8935a", Tailoring = "|cffe8d0a0",
}
-- vendor fillers left out of the "+ other material" hint (vials and threads)
local FILLER = {
  [3371] = true, [3372] = true, [8925] = true, [18256] = true,
  [2320] = true, [2321] = true, [4291] = true, [8343] = true, [14341] = true,
}

local DEFAULTS = { enabled = true, shiftOnly = false, allProfs = false, others = true, partners = true }

local db, chardb -- ReagentTipDB (account), ReagentTipCharDB (character)

local function msg(text) print(PREFIX .. text) end

local function inCombat() return InCombatLockdown and InCombatLockdown() end

----------------------------------------------------------------------
-- Recipe index from OneForAll (built once, on the first tooltip)
----------------------------------------------------------------------
local usedIn, madeBy  -- [itemID] = { recipe, ... } sorted by skill; [itemID] = recipe
local profList        -- OneForAll's profession names
local indexState      -- nil = not tried, "ok", or the reason it failed
local recipeCount = 0

local function getAPI()
  local api = _G.OneForAll_API
  if type(api) ~= "table" or type(api.version) ~= "number" or api.version < 1 then return nil end
  if type(api.GetProfessions) ~= "function" or type(api.GetRecipes) ~= "function" then return nil end
  return api
end

local function sortKey(r) return r.learnedAt or r.yellow or 0 end

local function buildIndex()
  local api = getAPI()
  if not api then indexState = "OneForAll is not loaded (or too old)"; return false end
  local ok, profs = pcall(api.GetProfessions)
  if not ok or type(profs) ~= "table" then indexState = "OneForAll_API.GetProfessions failed"; return false end
  usedIn, madeBy, profList, recipeCount = {}, {}, {}, 0
  for _, prof in ipairs(profs) do
    local okR, list = pcall(api.GetRecipes, prof)
    if okR and type(list) == "table" then
      profList[#profList + 1] = prof
      local byName = {}
      for _, r in ipairs(list) do
        if type(r) == "table" and type(r.name) == "string" and type(r.reagents) == "table" and #r.reagents > 0 then
          local first = byName[r.name]
          if first then
            -- the same recipe twice (faction or rank copies): one line, but every spell ID counts as known
            if r.spellID then first.ids[#first.ids + 1] = r.spellID end
          else
            r.profession = r.profession or prof
            r.ids = { r.spellID }
            byName[r.name] = r
            recipeCount = recipeCount + 1
            for _, x in ipairs(r.reagents) do
              local id = x.itemID
              if id then
                local t = usedIn[id]
                if not t then t = {}; usedIn[id] = t end
                t[#t + 1] = r
              end
            end
            if r.itemID and not madeBy[r.itemID] then madeBy[r.itemID] = r end
          end
        end
      end
    end
  end
  for _, t in pairs(usedIn) do
    table.sort(t, function(a, b)
      local ka, kb = sortKey(a), sortKey(b)
      if ka ~= kb then return ka < kb end
      return a.name < b.name
    end)
  end
  indexState = "ok"
  return true
end

local function index()
  if indexState == nil then buildIndex() end
  return indexState == "ok"
end

----------------------------------------------------------------------
-- The character: professions with skill, known recipes
----------------------------------------------------------------------
local myProfs -- [profession] = skill; nil = read again

local function readProfessions()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local list = { GetProfessions() }
    for k = 1, 6 do
      local idx = list[k]
      if idx then
        local ok, name, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
        if ok and rank then
          local prof = SKILL_LINE[skillLine]
          if not prof and PROF_COLOR[name] then prof = name end -- (English client: same names as OneForAll)
          if prof then out[prof] = rank end
        end
      end
    end
  end
  return out
end

local function profs()
  if myProfs then return myProfs end
  local out = readProfessions()
  -- early after login the list can be empty (OneForAll saw this on the Forever client): keep it only once it has something
  if next(out) then myProfs = out end
  return out
end

-- skill: the character's skill in r's profession. A recipe that needs more skill than that cannot be known, whatever the
-- profession window or IsPlayerSpell said (OneForAll filters the same way).
local function isKnown(r, skill)
  if skill and r.learnedAt and skill < r.learnedAt then return false end
  if r.knownFromStart then return true end
  local known = chardb and chardb.known
  for _, id in ipairs(r.ids or {}) do
    if known and known[id] then return true end
    if IsPlayerSpell then
      local ok, have = pcall(IsPlayerSpell, id)
      if ok and have then return true end
    end
  end
  return false
end

-- reads the open profession window: every recipe with learned = true is known, learned = false is not
local function scanWindow()
  local T = C_TradeSkillUI
  if not (chardb and T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return end
  for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }) do
    if T[fn] then
      local ok, yes = pcall(T[fn])
      if ok and yes then return end -- someone else's recipes
    end
  end
  local ok, ids = pcall(T.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" then return end
  local yes, no = 0, 0
  for _, id in ipairs(ids) do
    local okI, info = pcall(T.GetRecipeInfo, id)
    if okI and type(info) == "table" then
      if info.learned == true then chardb.known[id] = true; yes = yes + 1
      elseif info.learned == false then chardb.known[id] = nil; no = no + 1 end
    end
  end
  chardb.lastScan = { ids = #ids, learned = yes, notLearned = no, at = time and time() or 0 }
end

local scanPending = false
local function scanSoon()
  if scanPending then return end
  scanPending = true
  local function run() scanPending = false; pcall(scanWindow) end
  if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end

----------------------------------------------------------------------
-- Tooltip lines
----------------------------------------------------------------------
-- colour of a recipe for this skill (nil skill = profession not learned); second value: grey
local function difficulty(r, skill)
  if not skill then return WHITE, false end
  if r.learnedAt and skill < r.learnedAt then return RED, false end
  if r.yellow and skill < r.yellow then return ORANGE, false end
  if r.green and skill < r.green then return YELLOW, false end
  if r.grey and skill < r.grey then return GREEN, false end
  if r.grey then return GREY, true end
  return YELLOW, false
end

local function countOf(r, id)
  for _, x in ipairs(r.reagents) do if x.itemID == id then return x.count or 1 end end
  return 1
end

local function itemName(x)
  if x.name then return x.name end
  local n = GetItemInfo and GetItemInfo(x.itemID)
  return n or ("item " .. tostring(x.itemID))
end

-- "+ Briarthorn +1": the first other material, and how many more
local function partners(r, selfID)
  local first, more = nil, 0
  for _, x in ipairs(r.reagents) do
    if x.itemID ~= selfID and not FILLER[x.itemID] then
      if first then more = more + 1 else first = itemName(x) end
    end
  end
  if not first then return "" end
  return "+ " .. first .. (more > 0 and (" +" .. more) or "") .. "  "
end

local function label(r)
  return (string.gsub(r.name, "^Enchant ", "")) -- "Bracer - Minor Health": shorter, still clear
end

-- "Crafted with Alchemy 260 (check), makes 2" and the reagents below
local function addMadeFrom(tt, id, expand)
  local r = madeBy[id]
  if not r then return false end
  local mine = profs()
  local skill = mine[r.profession]
  if skill == nil and not (db.allProfs or expand) then return false end
  local col = difficulty(r, skill)
  local head = GREY .. "Crafted with|r " .. (PROF_COLOR[r.profession] or WHITE) .. r.profession .. "|r "
    .. col .. (r.learnedAt or "?") .. "|r"
  if skill and isKnown(r, skill) then head = head .. " " .. CHECK end
  if r.count and r.count > 1 then head = head .. GREY .. ", makes " .. r.count .. "|r" end
  local parts = {}
  for i, x in ipairs(r.reagents) do
    if i > 4 then parts[#parts + 1] = "+" .. (#r.reagents - 4); break end
    parts[#parts + 1] = (x.count or 1) .. "x " .. itemName(x)
  end
  tt:AddLine(" ")
  tt:AddLine(head)
  tt:AddLine("  Reagents: " .. table.concat(parts, ", "), 0.85, 0.85, 0.85, true)
  return true
end

-- the recipes to show of one profession: all of them when they fit; when there are more, grey ones are left out
-- first (the lowest first). Returns the list and how many are left out.
local function visible(list, skill, limit)
  local out = {}
  for _, r in ipairs(list) do out[#out + 1] = r end
  local i = 1
  while #out > limit and i <= #out do
    local _, grey = difficulty(out[i], skill)
    if grey then table.remove(out, i) else i = i + 1 end
  end
  local shown = {}
  for i = 1, math.min(limit, #out) do shown[i] = out[i] end
  return shown, #list - #shown
end

local function addUsedIn(tt, id, expand, spacer)
  local list = usedIn[id]
  if not list then return false end
  local mine = profs()
  local all = expand or db.allProfs
  local byProf, order, others = {}, {}, {}
  for _, r in ipairs(list) do
    local p = r.profession
    if mine[p] ~= nil or all then
      if not byProf[p] then byProf[p] = {}; order[#order + 1] = p end
      table.insert(byProf[p], r)
    else
      others[p] = (others[p] or 0) + 1
    end
  end
  local otherNames = {} -- professions you do not have: "Tailoring 2"
  if db.others then
    for p, n in pairs(others) do otherNames[#otherNames + 1] = p .. " " .. n end
    table.sort(otherNames)
  end
  if #order == 0 and #otherNames == 0 then return false end
  -- your professions first, then by name
  table.sort(order, function(a, b)
    local ha, hb = mine[a] ~= nil and 1 or 0, mine[b] ~= nil and 1 or 0
    if ha ~= hb then return ha > hb end
    return a < b
  end)
  if spacer then tt:AddLine(" ") end
  local budget = expand and TOTAL_SHIFT or TOTAL
  local rest = {} -- professions without lines of their own: no room left, then the ones you do not have
  for i, p in ipairs(order) do
    if budget <= 1 then
      for j = i, #order do rest[#rest + 1] = order[j] .. " " .. #byProf[order[j]] end
      break
    end
    local skill = mine[p]
    local recipes = byProf[p]
    local shown, hidden = visible(recipes, skill, math.min(expand and PER_PROF_SHIFT or PER_PROF, budget - 1))
    local head = (PROF_COLOR[p] or WHITE) .. p .. "|r" .. GREY .. " - " .. #recipes .. (#recipes == 1 and " recipe" or " recipes")
    tt:AddLine(head .. "|r")
    budget = budget - 1
    for _, r in ipairs(shown) do
      local col = difficulty(r, skill)
      local mark = (skill and isKnown(r, skill)) and (" " .. CHECK) or ""
      local left = "  " .. col .. (r.learnedAt or "?") .. "|r " .. label(r) .. mark
      local right = (db.partners and partners(r, id) or "") .. countOf(r, id) .. "x"
      tt:AddDoubleLine(left, right, 1, 1, 1, 0.55, 0.55, 0.55)
      budget = budget - 1
    end
    if hidden > 0 and #shown > 0 then
      tt:AddLine(GREY .. "  +" .. hidden .. " more" .. (expand and "" or " (hold Shift)") .. "|r")
      budget = budget - 1
    end
  end
  for _, n in ipairs(otherNames) do rest[#rest + 1] = n end
  if #rest > 0 then
    -- one line; "Also" only when there are recipes above it
    local text = #order > 0 and "  Also: " or "Recipes: "
    tt:AddLine(GREY .. text .. table.concat(rest, ", ") .. (expand and "" or " (hold Shift)") .. "|r")
  end
  return true
end

local function addLines(tt, id)
  if not (db and db.enabled) or type(id) ~= "number" or inCombat() then return false end
  if not index() then return false end
  if not usedIn[id] and not madeBy[id] then return false end
  local shift = IsShiftKeyDown and IsShiftKeyDown() and true or false
  if db.shiftOnly and not shift then return false end
  local a = addMadeFrom(tt, id, shift)
  local b = addUsedIn(tt, id, shift, not a)
  return a or b
end

local function safeAdd(tt, id)
  local ok, added = pcall(addLines, tt, id)
  return ok and added
end

local function itemIDFromLink(link)
  return link and tonumber(string.match(link, "item:(%d+)"))
end

local function hookTooltips()
  local proc = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
  local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
  if proc and itemType then
    proc(itemType, function(tt, data)
      if tt == GameTooltip or tt == ItemRefTooltip then safeAdd(tt, data and data.id) end
    end)
    return "TooltipDataProcessor"
  end
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tt and tt.HookScript and tt:HasScript("OnTooltipSetItem") then
      tt:HookScript("OnTooltipSetItem", function(self)
        local _, link = self:GetItem()
        if safeAdd(self, itemIDFromLink(link)) then self:Show() end
      end)
    end
  end
  return "OnTooltipSetItem"
end

-- Shift pressed or let go over an item of ours: draw the tooltip again, so the list grows at once
local function onModifier(key)
  if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
  if not (db and db.enabled) or inCombat() or not index() then return end
  local tt = GameTooltip
  if not (tt and tt:IsShown() and tt.GetItem and tt.RefreshData) then return end
  local ok, _, link = pcall(tt.GetItem, tt)
  local id = ok and itemIDFromLink(link)
  if id and (usedIn[id] or madeBy[id]) then pcall(tt.RefreshData, tt) end
end

----------------------------------------------------------------------
-- Settings: /rtip
----------------------------------------------------------------------
local SWITCHES = {
  shift = { "shiftOnly", "only while holding Shift" },
  all = { "allProfs", "all professions without Shift" },
  others = { "others", "line with the professions you do not have" },
  partners = { "partners", "\"+ other material\" hint" },
}

local function onOff(v) return v and "|cff40ff40on|r" or "|cffff4040off|r" end

local function status()
  index()
  msg("tooltip " .. onOff(db.enabled) .. ". Recipe data: " .. (indexState == "ok"
    and ("OneForAll " .. tostring(getAPI() and getAPI().GetVersion and getAPI().GetVersion() or "?") .. ", " .. recipeCount .. " recipes")
    or tostring(indexState or "not read yet")))
  local mine, parts = profs(), {}
  for p, s in pairs(mine) do parts[#parts + 1] = p .. " " .. s end
  table.sort(parts)
  local known = 0
  for _ in pairs(chardb.known) do known = known + 1 end
  msg("your professions: " .. (#parts > 0 and table.concat(parts, ", ") or "none") .. ". Known recipes saved: " .. known
    .. (chardb.lastScan and "" or " (open your profession window once)"))
  local sw = {}
  for k, v in pairs(SWITCHES) do sw[#sw + 1] = k .. " " .. onOff(db[v[1]]) end
  table.sort(sw)
  msg("switches: " .. table.concat(sw, ", "))
end

local function slash(input)
  local cmd = string.lower(string.match(input or "", "^%s*(%S*)") or "")
  if cmd == "on" or cmd == "off" then
    db.enabled = cmd == "on"; msg("tooltip " .. onOff(db.enabled))
  elseif SWITCHES[cmd] then
    local key, text = SWITCHES[cmd][1], SWITCHES[cmd][2]
    db[key] = not db[key]; msg(text .. ": " .. onOff(db[key]))
  elseif cmd == "status" then
    status()
  else
    msg("/rtip on | off, /rtip status, and switches: /rtip shift (" .. SWITCHES.shift[2] .. "), /rtip all ("
      .. SWITCHES.all[2] .. "), /rtip others, /rtip partners")
    status()
  end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local frame = CreateFrame("Frame")
local EVENTS = { "ADDON_LOADED", "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "TRADE_SKILL_SHOW",
  "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED", "MODIFIER_STATE_CHANGED" }
for _, e in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, e) end

frame:SetScript("OnEvent", function(_, event, a1)
  if event == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    ReagentTipDB = type(ReagentTipDB) == "table" and ReagentTipDB or {}
    for k, v in pairs(DEFAULTS) do if ReagentTipDB[k] == nil then ReagentTipDB[k] = v end end
    ReagentTipDB.showGrey = nil -- (0.1.0 switch, gone: grey recipes show whenever there is room)
    ReagentTipCharDB = type(ReagentTipCharDB) == "table" and ReagentTipCharDB or {}
    ReagentTipCharDB.known = type(ReagentTipCharDB.known) == "table" and ReagentTipCharDB.known or {}
    db, chardb = ReagentTipDB, ReagentTipCharDB
  elseif event == "PLAYER_LOGIN" then
    hookTooltips()
    SLASH_REAGENTTIP1, SLASH_REAGENTTIP2 = "/rtip", "/reagenttip"
    SlashCmdList.REAGENTTIP = slash
  elseif event == "MODIFIER_STATE_CHANGED" then
    onModifier(a1)
  elseif event == "NEW_RECIPE_LEARNED" then
    if chardb and type(a1) == "number" then chardb.known[a1] = true end
    myProfs = nil
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    myProfs = nil
    scanSoon()
  else -- SKILL_LINES_CHANGED, CHAT_MSG_SKILL: a skill-up or a profession learned / dropped
    myProfs = nil
  end
end)
