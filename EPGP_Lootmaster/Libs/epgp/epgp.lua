GetCustomSlotInfo = function(itemLink)
  if not itemLink then return end
  local GP = LibStub("LibGearPoints-1.0", true)
  if GP then
    local _, _, level, rarity, equipLoc = GP:GetValue(itemLink, true)
    return equipLoc, rarity, level
  end
  local _, _, rarity, level, _, _, _, _, equipLoc = GetItemInfo(itemLink)
  return equipLoc, rarity, level
end

GetGPValue = function(itemLink, noRecent)
  local GP = LibStub("LibGearPoints-1.0", true)
  if not itemLink then return end
  if GP then return GP:GetValue(itemLink, noRecent) end
  local equipLoc, rarity, level = GetCustomSlotInfo(itemLink)
  return nil, nil, level, rarity, equipLoc
end
