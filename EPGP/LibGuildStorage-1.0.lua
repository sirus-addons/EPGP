-- This library handles storing information in officer notes. It
-- streamlines and optimizes access to these notes. It should be noted
-- that the library does not have correct information until
-- PLAYER_ENTERING_WORLD is fired (for Ace authors this is after OnInitialize
-- is called). The API is as follows:
--
-- GetNote(name): Returns the officer note of member 'name'
--
-- SetNote(name, note): Sets the officer note of member 'name' to
-- 'note'
--
-- GetClass(name): Returns the class of member 'name'
--
-- GetGuildInfo(): Returns the guild info text
--
-- IsCurrentState(): Return true if the state of the library is current.
--
-- Snapshot(table): Write out snapshot in the table
-- provided. table.guild_info will contain the epgp clause in guild
-- info and table.notes a table of {name, class, note}.
--
-- Rollback(table): Given the table filled in by Snapshot, rollback
-- the state of the officer notes and guild info to that.
--
-- The library also fires the following messages, which you can
-- register for through RegisterCallback and unregister through
-- UnregisterCallback. You can also unregister all messages through
-- UnregisterAllCallbacks.
--
-- GuildInfoChanged(info): Fired when guild info has changed since its
--   previous state. The info is the new guild info.
--
-- GuildNoteChanged(name, note): Fired when a guild note changes. The
--   name is the name of the member of which the note changed and the
--   note is the new note.
--
-- StateChanged(): Fired when the state of the guild storage cache has
-- changed.
--
local MAJOR_VERSION = "LibGuildStorage-1.0"
local MINOR_VERSION = tonumber(("$Revision: 1306 $"):match("%d+")) or 0

local lib, oldMinor = LibStub:NewLibrary(MAJOR_VERSION, MINOR_VERSION)
if not lib then return end

local Debug = LibStub("LibDebug-1.0")

local CallbackHandler = LibStub("CallbackHandler-1.0")
if not lib.callbacks then
  lib.callbacks = CallbackHandler:New(lib)
end
local callbacks = lib.callbacks

if lib.frame then
  lib.frame:UnregisterAllEvents()
  lib.frame:SetScript("OnEvent", nil)
  lib.frame:SetScript("OnUpdate", nil)
else
  lib.frame = CreateFrame("Frame", MAJOR_VERSION .. "_Frame")
end
local frame = lib.frame
frame:Show()
frame:SetScript("OnEvent",
                function(self, event, ...)
                  lib[event](lib, ...)
                end)

local SetState

-- state of the cache: UNINITIALIZED, STALE,
-- STALE_WAITING_FOR_ROSTER_UPDATE, CURRENT, FLUSHING, REMOTE_FLUSHING
--
-- A complete graph of state changes is found in LibGuildStorage-1.0.dot
local state = "STALE_WAITING_FOR_ROSTER_UPDATE"
local initialized
local index
local nextRequest, remoteTimeout = 0, 0
local activeGuild, partial
-- name -> {note=, seen=, class=}
local cache = {}
-- pending notes to write out
local pending_note = {}
local guild_info = ""

function lib:GetNote(name)
  local e = cache[name]
  if e then return e.note end
end

function lib:SetNote(name, note)
  local e = cache[name]
  if e then
    if pending_note[name] then
      DEFAULT_CHAT_FRAME:AddMessage(
        string.format("Ignoring attempt to set note before flushing pending "..
                      "note for %s! "..
                      "current=[%s] pending=[%s] new[%s]. "..
                      "Please report this bug along with the actions that "..
                      "lead to this on https://github.com/sirus-addons/EPGP",
                    tostring(name),
                    tostring(e.note),
                    tostring(pending_note[name]),
                    tostring(note)))
    else
      pending_note[name] = note
      SetState("FLUSHING")
    end
    return e.note
  end
end

function lib:GetClass(name)
  local e = cache[name]
  if e then return e.class end
end

function lib:GetRank(name)
  local e = cache[name]
  if e then return e.rank end
end

function lib:GetGuildInfo()
  return guild_info
end

function lib:IsCurrentState()
  return state == "CURRENT" and IsInGuild() and activeGuild ~= nil and activeGuild == GetGuildInfo("player")
end

-- This is kept for historical reasons. See:
-- https://github.com/sirus-addons/EPGP.
function lib:Snapshot(t)
  assert(type(t) == "table")
  t.guild_info = guild_info:match("%-EPGP%-\n(.*)\n\%-EPGP%-")
  t.roster_info = {}
  for name,info in pairs(cache) do
    table.insert(t.roster_info, {name, info.class, info.note})
  end
end

--
-- Event handlers
--
RegisterAddonMessagePrefix("EPGP")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

function lib:CHAT_MSG_ADDON(prefix, msg, type, sender)
  if prefix == "EPGP" and type == "GUILD" and sender and Ambiguate(sender, "none") ~= UnitName("player") then
    if msg == "CHANGES_PENDING" then
      remoteTimeout = GetTime() + 15
      SetState("REMOTE_FLUSHING")
    elseif msg == "CHANGES_FLUSHED" then
      SetState("STALE_WAITING_FOR_ROSTER_UPDATE")
    end
  end
end

function lib:PLAYER_GUILD_UPDATE()
  local guild = IsInGuild() and GetGuildInfo("player") or nil
  if activeGuild and (not IsInGuild() or (guild and guild ~= activeGuild)) then
    for name in pairs(cache) do
      cache[name] = nil
      callbacks:Fire("GuildNoteDeleted", name)
    end
    wipe(pending_note)
    guild_info, index, initialized, partial = "", nil, nil, nil
    callbacks:Fire("GuildInfoChanged", guild_info)
    state = "STALE_WAITING_FOR_ROSTER_UPDATE"
    activeGuild = nil
  end
  if guild then activeGuild = guild end
  if IsInGuild() then
    frame:Show()
  else
    frame:Hide()
  end
  SetState("STALE_WAITING_FOR_ROSTER_UPDATE")
end

function lib:PLAYER_ENTERING_WORLD()
  lib:PLAYER_GUILD_UPDATE()
end

function lib:GUILD_ROSTER_UPDATE(loc)
  Debug("GUILD_ROSTER_UPDATE(%s)", tostring(loc))
  if state == "REMOTE_FLUSHING" or state == "FLUSHING" then return end
  SetState("STALE")
  index = nil
end

--
-- Locally defined functions
--

local valid_transitions = {
  STALE = {
    CURRENT = true,
    REMOTE_FLUSHING = true,
    STALE_WAITING_FOR_ROSTER_UPDATE = true,
  },
  STALE_WAITING_FOR_ROSTER_UPDATE = {
    STALE = true,
    FLUSHING = true,
  },
  CURRENT = {
    FLUSHING = true,
    REMOTE_FLUSHING = true,
    STALE = true,
  },
  FLUSHING = {
    STALE_WAITING_FOR_ROSTER_UPDATE = true,
  },
  REMOTE_FLUSHING = {
    STALE_WAITING_FOR_ROSTER_UPDATE = true,
  },
}

function SetState(new_state)
  if state == new_state then return end

  if not valid_transitions[state][new_state] then
    Debug("Ignoring state change %s -> %s", state, new_state)
    return
  else
    Debug("StateChanged: %s -> %s", state, new_state)
    state = new_state
    if new_state == "FLUSHING" and IsInGuild() then
      SendAddonMessage("EPGP", "CHANGES_PENDING", "GUILD")
    end
    callbacks:Fire("StateChanged")
  end
end

local function RequestRoster()
  if GetTime() >= nextRequest then
    nextRequest = GetTime() + 2
    GuildRoster()
  end
end

local function Frame_OnUpdate(self, elapsed)
  if state == "CURRENT" or not IsInGuild() then return end
  local guild = GetGuildInfo("player")
  if not guild then return end
  if activeGuild and guild ~= activeGuild then
    lib:PLAYER_GUILD_UPDATE()
    return
  end
  activeGuild = guild
  if state == "REMOTE_FLUSHING" then
    if GetTime() < remoteTimeout then return end
    SetState("STALE_WAITING_FOR_ROSTER_UPDATE")
  end
  if state == "STALE_WAITING_FOR_ROSTER_UPDATE" then
    RequestRoster()
    return
  end

  -- Sometimes GetNumGuildMembers returns 0. In this case return now,
  -- so that we call it again and get a proper value.
  local count = GetNumGuildMembers()
  if not count or count == 0 then
    RequestRoster()
    return
  end
  if not index or index > count then
    index, partial = 1, false
    for _, entry in pairs(cache) do entry.seen = nil end
  end

  -- Check guild info for changes.
  if index == 1 then
    local new_guild_info = GetGuildInfoText() or ""
    if new_guild_info ~= guild_info then
      guild_info = new_guild_info
      callbacks:Fire("GuildInfoChanged", guild_info)
    end
  end

  -- Read up to 100 members at a time.
  local last_index = math.min(index + 99, count)
  Debug("Processing from %d to %d members", index, last_index)

  for i = index, last_index do
    local name, rank, _, _, _, _, _, note, _, _, class = GetGuildRosterInfo(i)
    if name then
      name = Ambiguate(name, "none")
      local entry = cache[name]
      local pending = pending_note[name]
      if not entry then
        entry = {}
        cache[name] = entry
      end

      entry.rank = rank
      entry.class = class

      -- Mark this note as seen
      entry.seen = true
      if entry.note ~= note then
        entry.note = note
        -- We want to delay all GuildNoteChanged calls until we have a
        -- complete view of the guild, otherwise alts might not be
        -- rejected (we read alts note before we even know about the
        -- main).
        if initialized then
          callbacks:Fire("GuildNoteChanged", name, note)
        end
      end

      if pending then
        if CanEditOfficerNote() then
          GuildRosterSetOfficerNote(i, pending)
        else
          DEFAULT_CHAT_FRAME:AddMessage("EPGP: "..(ERR_GUILD_PERMISSIONS or "Нет прав для записи офицерской заметки"))
        end
        pending_note[name] = nil
      end
    else
      partial = true
    end
  end
  index = last_index + 1
  if index > count then
    index = nil
    if partial then
      if state == "STALE" then SetState("STALE_WAITING_FOR_ROSTER_UPDATE") end
      RequestRoster()
      return
    end
    -- We are done, we need to clear the seen marks and delete the
    -- unmarked entries. We also fire events for removed members now.
    for name, t in pairs(cache) do
      if t.seen then
        t.seen = nil
      else
        pending_note[name] = nil
        cache[name] = nil
        callbacks:Fire("GuildNoteDeleted", name)
      end
    end

    if not initialized then
      -- Now make all GuildNoteChanged calls because we have a full
      -- state.
      for name, t in pairs(cache) do
        callbacks:Fire("GuildNoteChanged", name, t.note)
      end
      initialized = true
      callbacks:Fire("StateChanged")
    end
    if state == "STALE" then
      SetState("CURRENT")
    elseif state == "FLUSHING" then
      if not next(pending_note) then
        SetState("STALE_WAITING_FOR_ROSTER_UPDATE")
        SendAddonMessage("EPGP", "CHANGES_FLUSHED", "GUILD")
      end
    end
  end
end

frame:SetScript("OnUpdate", Frame_OnUpdate)
GuildRoster()
