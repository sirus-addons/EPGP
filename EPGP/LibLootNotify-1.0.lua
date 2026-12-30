-- A library to allow registration of callbacks to receive
-- notifications on loot events.

local MAJOR_VERSION = "LibLootNotify-1.0"
local MINOR_VERSION = tonumber(("$Revision: 1023 $"):match("%d+")) or 0

local lib, oldMinor = LibStub:NewLibrary(MAJOR_VERSION, MINOR_VERSION)
if not lib then return end

local Debug = LibStub("LibDebug-1.0")

local AceTimer = LibStub("AceTimer-3.0")
local AceHook = LibStub("AceHook-3.0")
AceHook:Embed(lib)

local deformat = AceLibrary("Deformat-2.0")
local CallbackHandler = LibStub("CallbackHandler-1.0")

lib.callbacks = lib.callbacks or CallbackHandler:New(lib)
local callbacks = lib.callbacks

lib.frame = lib.frame or CreateFrame("Frame", MAJOR_VERSION .. "_Frame")
local frame = lib.frame

frame:UnregisterAllEvents()
frame:SetScript("OnEvent", nil)

local slots = {}
local pending = {}
local CONFIRM_TIMEOUT = 15

local function ItemKey(link)
  local key = link and link:match("item:[^|]+")
  return key and key:gsub("^(item:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:)[^:]*", "%1")
end

local function RemoveAssignment(data)
  if slots[data.slotID] == data then slots[data.slotID] = nil end
  for i, current in ipairs(pending) do
    if current == data then
      table.remove(pending, i)
      break
    end
  end
  if data.timer then
    AceTimer:CancelTimer(data.timer, true)
    data.timer = nil
  end
end

local function ParseLootMessage(msg)
  local player = UnitName("player")
  local item, quantity = deformat(msg, LOOT_ITEM_SELF_MULTIPLE)
  if item and quantity then
    return player, item, tonumber(quantity)
  end
  quantity = 1
  item = deformat(msg, LOOT_ITEM_SELF)
  if item then
    return player, item, tonumber(quantity)
  end

  player, item, quantity = deformat(msg, LOOT_ITEM_MULTIPLE)
  if player and item and quantity then
    return player, item, tonumber(quantity)
  end

  quantity = 1
  player, item = deformat(msg, LOOT_ITEM)
  return player, item, tonumber(quantity)
end

local function HandleLootMessage(msg)
  local name, link, quantity = ParseLootMessage(msg)
  local key = ItemKey(link)
  if not name or not key or not quantity then return end
  name = Ambiguate(name, "none")
  local matched
  for _, data in ipairs(pending) do
    if data.candidate == name and data.key == key and data.quantity == quantity then
      if not matched or data.timer then matched = data end
      if data.timer then break end
    end
  end
  if matched then RemoveAssignment(matched) end
  callbacks:Fire("LootReceived", name, link, quantity, matched and matched.slotID, matched and matched.assignment)
end

function lib:EmulateLoot(name, link)
  HandleLootMessage(LOOT_ITEM:format(name, link))
end

local function OnLootTimer(data)
  data.timer = nil
  RemoveAssignment(data)
  if data.assignment then
    callbacks:Fire("LootUnconfirmed", data.itemLink, data.slotID, data.assignment)
  end
end

local function LOOT_SLOT_CLEARED(event, slotID)
  local data = slots[slotID]
  if not data then return end
  slots[slotID] = nil
  data.timer = AceTimer:ScheduleTimer(OnLootTimer, CONFIRM_TIMEOUT, data)
end

local function TrackSlot(slotID, candidate, link, quantity, assignment)
  local key = ItemKey(link)
  if not candidate or not key then return end
  if slots[slotID] then RemoveAssignment(slots[slotID]) end
  local data = {
    candidate = Ambiguate(candidate, "none"),
    itemLink = link,
    key = key,
    quantity = quantity or 1,
    assignment = assignment or false,
    slotID = slotID,
  }
  slots[slotID] = data
  pending[#pending + 1] = data
end

function lib:TrackAssignment(slotID, candidate, link, assignment)
  TrackSlot(slotID, candidate, link, 1, assignment)
end

local function GiveMasterLootHandler(slotID, candidateID)
  if slotID > GetNumLootItems() then return end
  local candidate = GetMasterLootCandidate(slotID, candidateID)
  local link = GetLootSlotLink(slotID)
  if candidate and link then
    TrackSlot(slotID, candidate, link, (select(3, GetLootSlotInfo(slotID))))
  end
end

if lib:IsHooked("GiveMasterLoot") then lib:Unhook("GiveMasterLoot") end
lib:SecureHook("GiveMasterLoot", GiveMasterLootHandler)

--[[###############################################--
      REGISTER EVENTS
--###############################################]]--

frame:RegisterEvent("CHAT_MSG_LOOT")
frame:RegisterEvent("LOOT_SLOT_CLEARED")
frame:RegisterEvent("LOOT_CLOSED")
frame:SetScript("OnEvent",
                function(self, event, ...)
                  if event == "CHAT_MSG_LOOT" then
                    HandleLootMessage(...)
                  elseif event == "LOOT_SLOT_CLEARED" then
                    LOOT_SLOT_CLEARED(event, ...)
                  elseif event == "LOOT_CLOSED" then
                    for _, data in pairs(slots) do RemoveAssignment(data) end
                  end
                end)
frame:Show()
