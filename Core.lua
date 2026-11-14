-- Adds "#effect" to Auctionator Shopping searches:
--   sword #magical spells   -> swords whose tooltip mentions "magical spells"
--   #healing #spirit        -> every auction whose tooltip has both
-- Each result's tooltip is read and results without the text are dropped.
local L = AuctionatorEffects.Logic

local MAX_TRIES = 6
local RETRY_DELAY = 0.25

-- Tooltip text of an auction item key, as a list of strings.
local scanTip
local function ReadLines(key)
  local lines = {}
  if C_TooltipInfo and C_TooltipInfo.GetItemKey then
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
    return lines
  end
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
  if not ok then lines = {} end
  -- Uncached items give a short (or empty) tooltip at first: retry a few times.
  if #lines < 2 and self.tries < MAX_TRIES then
    C_Timer.After(RETRY_DELAY, function() self:Check() end)
    return
  end
  self.filterTracker:ReportFilterComplete(L.Matches(lines, self.effects))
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

local function SearchInShopping(text, minLevel, maxLevel)
  if not (AuctionatorTabs_Shopping and AuctionatorShoppingFrame) then
    return
  end
  local okCat, categoryKey = pcall(SelectedCategoryKey)
  local term = L.BuildTerm(text, okCat and categoryKey or "", minLevel, maxLevel)
  AuctionatorTabs_Shopping:Click()
  C_Timer.After(0, function()
    WrapCreateSearchTerm(AuctionatorShoppingFrame.SearchProvider)
    AuctionatorShoppingFrame:DoSearch({ term }, {})
    if AuctionatorShoppingFrame.SearchOptions then
      AuctionatorShoppingFrame.SearchOptions:SetSearchTerm(term)
    end
    if Auctionator.Shopping and Auctionator.Shopping.Recents then
      Auctionator.Shopping.Recents.Save(term)
    end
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
