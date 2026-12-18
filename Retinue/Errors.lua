-- Errors: a log of what went wrong in any addon, or in the game's own interface.
--
-- The game keeps every script error of the session in its own error window, even while that
-- window is switched off, and starts before any addon loads. So there is no need to take over
-- error handling: this only reads that list, and keeps it between sessions.
--
--   the game's list, blocked actions -> ns.ErrorLog() -> Views.lua
--                                    -> RetinueErrors, when you log out
local _, ns = ...

local KEEP = 50            -- errors kept from earlier sessions
local MAX_TEXT = 4000      -- characters kept of each long text
local CHECK = 3            -- seconds between looks for something new
local WARNING = 1          -- the game's number for a warning, as opposed to an error

local blocked = {}         -- actions the game refused an addon, which it doesn't list as errors
local noticed = {}         -- addons already mentioned in chat
local seen, cleared = 0, 0 -- how far into the game's list we have looked, and where Clear left off

local function plain(text)
	if ns.IsSecret(text) then return "(hidden by the game)" end
	return tostring(text or ""):sub(1, MAX_TEXT)
end

-- The addon at fault: named in the message, or failing that the first one in the call stack.
local function culprit(message, stack)
	local name = message:match("[Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]")
	if name then return name:find("^Blizzard_") and "The game" or name end
	for other in stack:gmatch("[Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]") do
		if not other:find("^Blizzard_") then return other end
	end
	return "The game"
end

local function gameList()
	return ScriptErrorsFrame and ScriptErrorsFrame.errorData or {}
end

local function read(data)
	local message, stack = plain(data.message), plain(data.stack)
	return {
		message = message, stack = stack, locals = plain(data.locals), time = plain(data.time),
		count = ns.IsSecret(data.count) and 1 or data.count or 1,
		addon = culprit(message, stack), warning = data.messageType == WARNING or nil,
	}
end

-- This session's errors and those kept from before, newest first.
function ns.ErrorLog()
	local now, all = {}, gameList()
	for i = #all, cleared + 1, -1 do now[#now + 1] = read(all[i]) end
	for i = #blocked, 1, -1 do now[#now + 1] = blocked[i] end
	return now, RetinueErrors or {}
end

function ns.ClearErrors()
	cleared = #gameList()   -- the list belongs to the game, so skip past it instead of emptying it
	wipe(blocked)
	RetinueErrors = {}
	ns.UpdateErrorMark()
	ns.Touch()
end

function ns.ErrorText(e)
	local lines = { e.message, "", ("Addon: %s"):format(e.addon), ("Time: %s"):format(e.time), ("Count: %d"):format(e.count) }
	for _, part in ipairs({ { "Stack", e.stack }, { "Locals", e.locals } }) do
		if part[2] and part[2] ~= "" then
			lines[#lines + 1] = ""
			lines[#lines + 1] = part[1] .. ":"
			lines[#lines + 1] = part[2]
		end
	end
	return (table.concat(lines, "\n"):gsub("|", "||"))   -- shown as typed, not as colours
end

---------------------------------------------------------------------------------------------
-- Noticing new ones

local function notice(addon)
	if noticed[addon] or not ns.options.errorNotices then return end
	noticed[addon] = true
	ns.Print((addon == "The game" and "The game's interface" or addon) .. " had an error. /ret errors has the details.")
end

local function check()
	local all = gameList()
	if #all == seen then return end
	local from = seen + 1
	seen = #all   -- first, so that a problem below can't repeat
	for i = from, #all do
		local e = read(all[i])
		if not e.warning then notice(e.addon) end
	end
	ns.UpdateErrorMark()
	ns.Touch()
end

local function refused(addon, action)
	if ns.IsSecret(addon) or ns.IsSecret(action) then return end
	local message = ("%s tried to use %s, which the game doesn't allow it to do."):format(tostring(addon), tostring(action))
	for _, e in ipairs(blocked) do
		if e.message == message then
			e.count = e.count + 1
			return
		end
	end
	blocked[#blocked + 1] = { message = message, addon = tostring(addon), time = date(), count = 1 }
	ns.UpdateErrorMark()
	ns.Touch()
end
ns.On("ADDON_ACTION_BLOCKED", refused)
ns.On("ADDON_ACTION_FORBIDDEN", refused)

ns.On("PLAYER_LOGIN", function()
	C_Timer.NewTicker(CHECK, ns.Guard("errors", check))   -- guarded, or it could end up logging itself
end)

ns.On("PLAYER_LOGOUT", function()
	local now, before = ns.ErrorLog()
	local kept, have = {}, {}
	for _, list in ipairs({ now, before }) do
		for _, e in ipairs(list) do
			if #kept < KEEP and not have[e.message] then
				have[e.message] = true
				kept[#kept + 1] = e
			end
		end
	end
	RetinueErrors = kept
end)
