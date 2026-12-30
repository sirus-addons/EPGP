local mod = EPGP:NewModule("warnings", "AceHook-3.0", "AceEvent-3.0")

local L = LibStub("AceLocale-3.0"):GetLocale("EPGP")

StaticPopupDialogs["EPGP_OFFICER_NOTE_WARNING"] = {
  text = L["EPGP is using Officer Notes for data storage. Do you really want to edit the Officer Note by hand?"],
  button1 = YES,
  button2 = NO,
  timeout = 0,
  OnAccept = function(self, member)
               self:Hide()
               if member and CanEditOfficerNote() and GetGuildRosterInfo(GetGuildRosterSelection()) == member then
                 StaticPopup_Show("SET_GUILDOFFICERNOTE")
               end
             end,
  whileDead = 1,
  hideOnEscape = 1,
  showAlert = 1,
  enterClicksFirstButton = 1,
}

StaticPopupDialogs["EPGP_MULTIPLE_MASTERS_WARNING"] = {
  text = L["Make sure you are the only person changing EP and GP. If you have multiple people changing EP and GP at the same time, for example one awarding EP and another crediting GP, you *are* going to have data loss."],
  button1 = OKAY,
  showAlert = 1,
  enterClicksFirstButton = 1,
  timeout = 15,
}

mod.dbDefaults = {
  profile = {
    enabled = true,
  }
}

local function OfficerNoteWarning()
  if not StaticPopup_Visible("SET_GUILDOFFICERNOTE") then return end
  local member = GetGuildRosterInfo(GetGuildRosterSelection())
  if not member or not CanEditOfficerNote() then return end
  StaticPopup_Hide("SET_GUILDOFFICERNOTE")
  StaticPopup_Show("EPGP_OFFICER_NOTE_WARNING", nil, nil, member)
end

function mod:HookOfficerNote()
  local frame = GuildMemberOfficerNoteBackground
  if not frame or not frame:HasScript("OnMouseUp") then return end
  self:UnregisterEvent("ADDON_LOADED")
  self:SecureHookScript(frame, "OnMouseUp", OfficerNoteWarning)
  return true
end

function mod:OnDisable()
  EPGP.UnregisterAllCallbacks(self)
  StaticPopup_Hide("EPGP_OFFICER_NOTE_WARNING")
end

function mod:OnEnable()
  if not self:HookOfficerNote() then
    self:RegisterEvent("ADDON_LOADED", "HookOfficerNote")
  end

  local events_for_multiple_masters_warning = {
    "StartRecurringAward",
    "EPAward",
    "GPAward",
  }

  -- We want to show this warning just once.
  local function multiple_masters_warning()
    StaticPopup_Show("EPGP_MULTIPLE_MASTERS_WARNING")
    for _, event in pairs(events_for_multiple_masters_warning) do
      EPGP.UnregisterCallback(self, event)
    end
  end

  for _, event in pairs(events_for_multiple_masters_warning) do
    EPGP.RegisterCallback(self, event, multiple_masters_warning)
  end
end
