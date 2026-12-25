local _, Addon = ...
-- luacheck: read globals C_Timer

-- Support for the account export written on PLAYER_LOGOUT (GitHub issue 1). A normal logout can drop the character's
-- data before that event, and a dropped read looks exactly like an empty one; /reload still returns everything.
--  * Equipment and Bags keep a session-only capture from play, taken only while Account Export is on.
--  * Every other live section stops claiming confirmed emptiness once the inventory is visibly gone.
-- Events: SystemDocumentation.lua (71139). C_Timer.After: UITimerDocumentation.lua.

local CHANGE_DELAY = 0.5
local RETRY_DELAYS = { 2, 5, 15 }
local readers, queued = {}, {}

-- reader(self, savedAt) stores its own capture and returns true while item data is still loading.
function Addon:RegisterLogoutCapture(name, reader)
    readers[name] = reader
end

local function run(self, name, attempt)
    if self.outOfWorld or not self:IsAutoSaveEnabled() then return end
    local savedAt = self:Now()
    if not self:IsValidEpoch(savedAt) then return end
    if readers[name](self, savedAt) and RETRY_DELAYS[attempt] then
        self:QueueCapture(name, RETRY_DELAYS[attempt], attempt + 1)
    end
end

-- Reads run from a timer, never inside the event itself: signals raised while the client tears the character down
-- cannot overwrite a good capture, because no later frame runs. Requests with the same delay share one timer.
function Addon:QueueCapture(name, delay, attempt)
    delay, attempt = delay or CHANGE_DELAY, attempt or 1
    if self.outOfWorld or not self:IsAutoSaveEnabled() then return end
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
    local batch = queued[delay]
    if batch then
        batch[name] = math.min(batch[name] or attempt, attempt)
        return
    end
    batch = { [name] = attempt }
    queued[delay] = batch
    C_Timer.After(delay, function()
        queued[delay] = nil
        for due, tries in pairs(batch) do
            local ok, err = pcall(run, self, due, tries)
            if not ok and #self.handlerErrors < 20 then
                self.handlerErrors[#self.handlerErrors + 1] = due .. " capture: " .. self:Failure(err).reason
            end
        end
    end)
end

function Addon:QueueCaptures(delay)
    for name in pairs(readers) do self:QueueCapture(name, delay) end
end

Addon:On("PLAYER_ENTERING_WORLD", function(self)
    self.outOfWorld = nil
    self:QueueCaptures()
end)
Addon:On("PLAYER_LEAVING_WORLD", function(self) self.outOfWorld = true end)
-- The logout/quit countdown starts while the character is still in the world: refresh on the next frame.
for _, event in ipairs({ "PLAYER_CAMPING", "PLAYER_QUITING" }) do
    Addon:On(event, function(self) self:QueueCaptures(0) end)
end

-- A probe that ran and returned only nils. Restricted, failed or missing functions carry no values.
local function returnedNothing(result)
    if type(result.values) ~= "table" then return false end
    for key in pairs(result.values) do
        if key ~= "n" then return false end
    end
    return true
end

-- Positive evidence that the client dropped the character: a backpack without slots, or gear captured in this
-- session that no longer has a single item ID.
function Addon:InventoryCleared()
    local index = type(Enum) == "table" and Enum.BagIndex
    local backpack = type(index) == "table" and index.Backpack
    if type(backpack) == "number"
        and self:Val(self:Probe("C_Container.GetContainerNumSlots", backpack)) == 0 then return true end
    local saved = self.equipmentCapture
    if not saved or saved.summary.equipped == 0 then return false end
    for _, slot in ipairs(saved.slots) do
        if slot.occupied and not returnedNothing(self:Probe("GetInventoryItemID", "player", slot.slotID)) then
            return false
        end
    end
    return true
end

-- These hold saved snapshots, which stay valid (and must not be edited) whatever the live client returns.
local SNAPSHOT_SECTIONS = { bank = true, flightpaths = true, professions = true }
local WITHDRAWN = "read while logging out, after the client dropped character data; not proof of none"

function Addon:WithdrawEmpty(name, section)
    if SNAPSHOT_SECTIONS[name] or section.savedAt then return end
    local seen = {}
    local function walk(node)
        if seen[node] then return end
        seen[node] = true
        if node.status == "empty" and not node.info then
            node.status = "not_collected"
            node.reason = (node.reason and (node.reason .. "; ") or "") .. WITHDRAWN
        end
        for key, child in pairs(node) do
            if type(child) == "table" and (key ~= "values" or not node.api) then walk(child) end
        end
    end
    walk(section)
end
