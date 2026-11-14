-- Adds "#effect" to Auctionator Shopping searches:
--   sword #magical spells   -> swords whose tooltip mentions "magical spells"
--   #healing #spirit        -> every auction whose tooltip has both
-- Each result's tooltip is read and results without the text are dropped.
local L = AuctionatorEffects.Logic

-- /aeffects debug: print what each search does (until /reload).
local debugOn = false
local function Debug(...)
  if debugOn then
    print("|cffffd200AE|r", ...)
  end
end
SLASH_AUCTIONATOREFFECTS1 = "/aeffects"
SlashCmdList.AUCTIONATOREFFECTS = function()
  debugOn = not debugOn
  print("|cffffd200Auctionator Effects:|r debug " .. (debugOn and "on" or "off"))
end

local MAX_TRIES = 8
local RETRY_DELAY = 0.25

-- Tooltip text of an auction item key, as a list of strings.
local scanTip
-- Both the data API and a hidden tooltip are read: on random-suffix items
-- ("of the Channeler") one of them can miss the suffix stats.
local function ReadInfoLines(key, lines)
  if not (C_TooltipInfo and C_TooltipInfo.GetItemKey) then
    return
  end
  local info = C_TooltipInfo.GetItemKey(key.itemID, key.itemLevel or 0, key.itemSuffix or 0)
  if info and info.lines then
    for _, line in ipairs(info.lines) do
      if line.leftText == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
        TooltipUtil.SurfaceArgs(line)
      end
      if line.leftText then table.insert(lines, line.leftText) end
      if line.rightText then table.insert(lines, line.rightText) end
    end
  end
end

local function ReadTipLines(key, lines)
  if not scanTip then
    scanTip = CreateFrame("GameTooltip", "AuctionatorEffectsScanTip", nil, "GameTooltipTemplate")
  end
  scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
  scanTip:SetItemKey(key.itemID, key.itemLevel or 0, key.itemSuffix or 0)
  for i = 1, scanTip:NumLines() do
    local left = _G["AuctionatorEffectsScanTipTextLeft" .. i]
    local right = _G["AuctionatorEffectsScanTipTextRight" .. i]
    if left and left:GetText() then table.insert(lines, left:GetText()) end
    if right and right:GetText() then table.insert(lines, right:GetText()) end
  end
  scanTip:Hide()
end

local function ReadLines(key)
  local lines = {}
  pcall(ReadInfoLines, key, lines)
  if scanTip == nil or scanTip.SetItemKey then
    pcall(ReadTipLines, key, lines)
  end
  return lines
end

-- Auctionator filter: reports true when the tooltip holds every effect.
local EffectFilterMixin = {}

function EffectFilterMixin:Init(filterTracker, browseResult, effects)
  self.filterTracker = filterTracker
  self.key = browseResult.itemKey
  self.effects = effects
  self.tries = 0
  Auctionator.AH.GetItemKeyInfo(self.key, function()
    self:Check()
  end)
end

function EffectFilterMixin:Check()
  self.tries = self.tries + 1
  local ok, lines = pcall(ReadLines, self.key)
  local err
  if not ok then err, lines = lines, {} end
  local match = L.Matches(lines, self.effects)
  -- Uncached items (and their suffix stats) can arrive late: before dropping
  -- an item, look again a few times.
  if not match and self.tries < MAX_TRIES then
    C_Timer.After(RETRY_DELAY, function() self:Check() end)
    return
  end
  Debug(self.key.itemID, "suffix " .. tostring(self.key.itemSuffix), lines[1] or "?",
    #lines .. " lines", match and "KEEP" or "drop", err and ("error: " .. tostring(err)) or "")
  self.filterTracker:ReportFilterComplete(match)
end

-- Strip "#effect" before Auctionator parses the term; keep it as an extra filter.
local wrappers = {}

local function WrapCreateSearchTerm(target)
  if not target or not target.CreateSearchTerm or wrappers[target.CreateSearchTerm] then
    return
  end
  local original = target.CreateSearchTerm
  local wrapper = function(self, term, ...)
    local clean, effects = L.SplitEffect(term)
    local result = original(self, clean, ...)
    Debug("search", clean, effects and table.concat(effects, " + ") or "no #")
    if effects and type(result) == "table" and type(result.extraFilters) == "table" then
      result.extraFilters.effect = effects
    end
    return result
  end
  wrappers[wrapper] = true
  target.CreateSearchTerm = wrapper
end

local function Install()
  local filters = Auctionator and Auctionator.Search and Auctionator.Search.Filters
  if not (AuctionatorDirectSearchProviderMixin and filters and filters.Create
      and Auctionator.AH and Auctionator.AH.GetItemKeyInfo) then
    return false
  end

  WrapCreateSearchTerm(AuctionatorDirectSearchProviderMixin)

  local originalCreate = filters.Create
  filters.Create = function(browseResult, allFilters, filterTracker)
    local result = originalCreate(browseResult, allFilters, filterTracker)
    Debug("result", browseResult.itemKey and browseResult.itemKey.itemID, allFilters and allFilters.effect and "checking" or "no effect")
    if type(allFilters) == "table" and allFilters.effect then
      table.insert(result, CreateAndInitFromMixin(EffectFilterMixin, filterTracker, browseResult, allFilters.effect))
    end
    return result
  end
  return true
end

local installed = Install()

-- Blizzard Buy tab: a search with "#" is handed to the Shopping tab, which
-- can filter. Blizzard's own results are never touched (keeps buying untainted).
local function SelectedCategoryKey()
  local list = AuctionHouseFrame.CategoriesList
  if not (list and list.GetSelectedCategory and AuctionCategories) then
    return ""
  end
  local names = {}
  local node = { subCategories = AuctionCategories }
  for _, index in ipairs({ list:GetSelectedCategory() }) do
    node = node and node.subCategories and node.subCategories[index]
    if not (node and node.name) then
      break
    end
    table.insert(names, node.name)
  end
  return table.concat(names, "/")
end

-- Blizzard's own (empty) answer to the "#" query must land before Shopping
-- searches, or Auctionator takes it as its own result and stops with nothing.
local pendingTerm
local waiter = CreateFrame("Frame")

local function RunPending()
  waiter:UnregisterAllEvents()
  local term = pendingTerm
  pendingTerm = nil
  if not term then
    return
  end
  C_Timer.After(0.1, function()
    WrapCreateSearchTerm(AuctionatorShoppingFrame.SearchProvider)
    Debug("term", term)
    AuctionatorShoppingFrame:DoSearch({ term }, {})
    if AuctionatorShoppingFrame.SearchOptions then
      AuctionatorShoppingFrame.SearchOptions:SetSearchTerm(term)
    end
    if Auctionator.Shopping and Auctionator.Shopping.Recents then
      Auctionator.Shopping.Recents.Save(term)
    end
  end)
end

waiter:SetScript("OnEvent", RunPending)

local function SearchInShopping(text, minLevel, maxLevel)
  if not (AuctionatorTabs_Shopping and AuctionatorShoppingFrame) then
    return
  end
  local okCat, categoryKey = pcall(SelectedCategoryKey)
  pendingTerm = L.BuildTerm(text, okCat and categoryKey or "", minLevel, maxLevel)
  AuctionatorTabs_Shopping:Click()
  waiter:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  waiter:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  local myTerm = pendingTerm
  C_Timer.After(2, function()
    if pendingTerm == myTerm then RunPending() end
  end)
end

local buyHooked = false
local function HookBuyTab()
  if buyHooked or not AuctionHouseFrame then
    return
  end
  buyHooked = true
  if AuctionHouseFrame.SendBrowseQuery then
    hooksecurefunc(AuctionHouseFrame, "SendBrowseQuery", function(_, searchString, minLevel, maxLevel)
      if type(searchString) == "string" and searchString:find("#", 1, true) then
        SearchInShopping(searchString, minLevel, maxLevel)
      end
    end)
  else
    local bar = AuctionHouseFrame.SearchBar
    local button = bar and bar.SearchButton
    if button then
      button:HookScript("OnClick", function()
        local text = bar.SearchBox and bar.SearchBox:GetText()
        if text and text:find("#", 1, true) then
          SearchInShopping(text)
        end
      end)
    end
  end
end

-- Shopping frame is built when the auction house first opens; wrap its copy
-- too in case it was created before this file ran.
local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function()
  if not installed then
    print("|cffffd200Auctionator Effects:|r this Auctionator version isn't supported.")
    events:UnregisterAllEvents()
    return
  end
  C_Timer.After(0, function()
    if AuctionatorShoppingFrame then
      WrapCreateSearchTerm(AuctionatorShoppingFrame.SearchProvider)
    end
  end)
  HookBuyTab()
end)
