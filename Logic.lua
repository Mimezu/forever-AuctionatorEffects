-- Pure helpers (no WoW API), tested with lua5.1 in tests\.
AuctionatorEffects = AuctionatorEffects or {}
local L = {}
AuctionatorEffects.Logic = L

local DIVIDER = ";" -- Auctionator.Constants.AdvancedSearchDivider

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "sword #magical spells;2;..." -> "sword;2;...", {"magical spells"}
-- Several effects: "#healing #spirit" (all must match).
-- Only the name part (before the first ";") is read.
function L.SplitEffect(term)
  if type(term) ~= "string" then
    return term, nil
  end
  local name, rest = term:match("^([^" .. DIVIDER .. "]*)(.*)$")
  if not name:find("#", 1, true) then
    return term, nil
  end
  local effects = {}
  local head = name:gsub("#([^#]*)", function(effect)
    effect = trim(effect):lower()
    if effect ~= "" then
      table.insert(effects, effect)
    end
    return ""
  end)
  if #effects == 0 then
    return trim(head) .. rest, nil
  end
  return trim(head) .. rest, effects
end

-- Auctionator advanced term: name;category;minIlvl;maxIlvl;minLevel;maxLevel
function L.BuildTerm(text, categoryKey, minLevel, maxLevel)
  local function num(n)
    n = tonumber(n)
    return (n and n > 0) and tostring(n) or ""
  end
  local term = (text or "") .. DIVIDER .. (categoryKey or "") .. DIVIDER .. DIVIDER .. DIVIDER
    .. num(minLevel) .. DIVIDER .. num(maxLevel)
  return (term:gsub(DIVIDER .. "+$", ""))
end

-- Removes colour codes and textures, lowercases.
function L.CleanLine(text)
  if type(text) ~= "string" then
    return ""
  end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
  return text:lower()
end

-- lines: list of strings. effects: list of lowercased needles.
function L.Matches(lines, effects)
  local all = {}
  for _, line in ipairs(lines) do
    table.insert(all, L.CleanLine(line))
  end
  local text = table.concat(all, "\n")
  for _, effect in ipairs(effects) do
    if not text:find(effect, 1, true) then
      return false
    end
  end
  return true
end

return L
