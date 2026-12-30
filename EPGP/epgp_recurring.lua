local L = LibStub("AceLocale-3.0"):GetLocale("EPGP")
local GS = LibStub("LibGuildStorage-1.0")

local callbacks = EPGP.callbacks

local frame = CreateFrame("Frame", "EPGP_RecurringAwardFrame")
local timeout = 0
local function AwardScope()
  if IsInRaid() then return "raid" end
  if EPGP:IsAnyMemberInExtrasList() then return "selection" end
  return "guild"
end

local function ValidSchedule(vars)
  local amount = vars.next_award_amount
  local period = vars.recurring_ep_period_mins
  return type(vars.next_award) == "number" and vars.next_award_scope == AwardScope()
    and type(vars.next_award_reason) == "string" and vars.next_award_reason ~= ""
    and type(amount) == "number" and amount ~= 0 and math.abs(amount) <= 99999 and amount == math.floor(amount)
    and type(period) == "number" and period >= 1 and period == math.floor(period)
    and (vars.next_award_gp == nil or type(vars.next_award_gp) == "boolean")
    and IsInGuild() and CanEditOfficerNote()
end

local function RecurringTicker(self, elapsed)
  -- EPGP's db is available after GUILD_ROSTER_UPDATE. So we have a
  -- guard.
  if not EPGP.db then return end

  local vars = EPGP.db.profile
  if not ValidSchedule(vars) then
    EPGP:StopRecurringEP(true)
    return
  end
  local now = GetTime()
  if now > vars.next_award and GS:IsCurrentState() then
    if vars.next_award_gp then
      EPGP:IncMassGPBy(vars.next_award_reason, vars.next_award_amount)
    else
      EPGP:IncMassEPBy(vars.next_award_reason, vars.next_award_amount)
    end
    local period = vars.recurring_ep_period_mins * 60
    vars.next_award = vars.next_award + period
    if vars.next_award <= now then vars.next_award = now + period end
  end
  timeout = timeout + elapsed
  if timeout > 0.5 then
    callbacks:Fire("RecurringAwardUpdate",
                   vars.next_award_reason,
                   vars.next_award_amount,
                   vars.next_award - now)
    timeout = 0
  end
end
frame:SetScript("OnUpdate", RecurringTicker)
frame:Hide()

local function StartRecurring(reason, amount, isGP)
  local vars = EPGP.db and EPGP.db.profile
  if not vars or vars.next_award or not IsInGuild() then return false end
  local canAward = isGP and EPGP.CanIncGPBy or EPGP.CanIncEPBy
  if not canAward(EPGP, reason, amount) then return false end
  vars.recurring_ep_period_mins = EPGP:RecurringEPPeriodMinutes()
  vars.next_award_scope = AwardScope()
  vars.next_award_gp = isGP
  vars.next_award_reason = reason
  vars.next_award_amount = amount
  vars.next_award = GetTime() + vars.recurring_ep_period_mins * 60
  frame:Show()
  callbacks:Fire("StartRecurringAward", reason, amount, vars.recurring_ep_period_mins)
  return true
end

function EPGP:StartRecurringEP(reason, amount)
  return StartRecurring(reason, amount, false)
end

function EPGP:StartRecurringGP(reason, amount)
  return StartRecurring(reason, amount, true)
end

StaticPopupDialogs["EPGP_RECURRING_RESUME"] = {
  text = "%s",
  button1 = YES,
  button2 = NO,
  timeout = 0,
  hideOnEscape = 1,
  whileDead = 1,
  OnAccept = function()
               if not EPGP.db then return end
               if not EPGP:CanResumeRecurringEP() then
                 EPGP:CancelRecurringEP()
                 return
               end
               callbacks:Fire("ResumeRecurringAward",
                              EPGP.db.profile.next_award_reason,
                              EPGP.db.profile.next_award_amount,
                              EPGP.db.profile.recurring_ep_period_mins)
               frame:Show()
             end,
  OnCancel = function(self, data, reason)
               if reason ~= "override" and EPGP.db then
                 EPGP:CancelRecurringEP()
               end
             end,
}

function EPGP:ResumeRecurringEP()
  local vars = EPGP.db.profile

  local period_secs = vars.recurring_ep_period_mins * 60
  local timeout = vars.next_award + period_secs - GetTime()
  StaticPopupDialogs["EPGP_RECURRING_RESUME"].timeout = timeout

  local message = vars.next_award_gp and L["Do you want to resume recurring award (%s) %d GP/%s?"]
    or L["Do you want to resume recurring award (%s) %d EP/%s?"]
  StaticPopup_Show(
    "EPGP_RECURRING_RESUME",
    -- We need to do the formatting here because static popups do
    -- not allow for 3 arguments to the formatting function.
    message:format(
      vars.next_award_reason,
      vars.next_award_amount,
      EPGP:RecurringEPPeriodString()))
end

function EPGP:CanResumeRecurringEP()
  local vars = EPGP.db.profile
  local now = GetTime()
  if not ValidSchedule(vars) or vars.next_award_scope == "selection" then return false end

  local period_secs = vars.recurring_ep_period_mins * 60
  local last_award = vars.next_award - period_secs
  local next_next_award = vars.next_award + period_secs
  if last_award < now and now < next_next_award then
    return true
  end
  return false
end

function EPGP:CancelRecurringEP()
  StaticPopup_Hide("EPGP_RECURRING_RESUME")
  local vars = EPGP.db.profile
  vars.next_award_reason = nil
  vars.next_award_amount = nil
  vars.next_award = nil
  vars.next_award_gp = nil
  vars.next_award_scope = nil
  frame:Hide()
end

function EPGP:StopRecurringEP(silent)
  self:CancelRecurringEP()

  callbacks:Fire("StopRecurringAward", silent)
  return true
end
function EPGP:RunningRecurringEP()
  return EPGP.db ~= nil and EPGP.db.profile.next_award ~= nil and not EPGP.db.profile.next_award_gp
end

function EPGP:RunningRecurringGP()
  return EPGP.db ~= nil and EPGP.db.profile.next_award ~= nil and EPGP.db.profile.next_award_gp == true
end

function EPGP:RecurringEPPeriodMinutes(val)
  local vars = EPGP.db.profile
  if val == nil then
    local period = vars.recurring_ep_period_mins
    if type(period) ~= "number" or period < 1 or period ~= math.floor(period) then return 15 end
    return period
  end
  if not vars.next_award and type(val) == "number" and val >= 1 and val == math.floor(val) then
    vars.recurring_ep_period_mins = val
  end
end

function EPGP:RecurringEPPeriodString()
  local vars = EPGP.db.profile
  local fmt, val = SecondsToTimeAbbrev(vars.recurring_ep_period_mins * 60)
  return fmt:format(val)
end
