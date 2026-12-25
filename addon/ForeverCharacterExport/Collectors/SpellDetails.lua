local _, Addon = ...
-- luacheck: read globals Enum

-- SpellBookDocumentation.lua and SpellBookConstantsDocumentation.lua describe the player bank
-- and its entries. The Camelot spellbook skips hidden skill lines.
-- SpellDocumentation.lua declares the detail getters and SPELL_TEXT_UPDATE.
-- The pinned CombatAudioAlertManager.lua (CheckUnitCastTime, ProcessCastState) converts positive
-- SpellInfo.castTime from milliseconds and handles channels separately. A zero needs tooltip evidence.
-- SpellSharedDocumentation.lua defines SpellPowerCostInfo. Preserve fields outside that schema.

local ITEM_SPELL, ITEM_FUTURE, ITEM_PET_ACTION, ITEM_FLYOUT = 1, 2, 3, 4
local COMPACT_SPELLS = 10 -- spells detailed in the default compact mode
local FULL_SPELLS = 250 -- spells detailed in full mode (cap, with a truncated marker)
local DESC_MAX = 500 -- characters of one description printed (cap, with a truncated marker)

local function isNumber(v)
    return type(v) == "number"
end

-- Count text updates without requesting spell data or changing the captured snapshot.
Addon.spellTextUpdates = 0
Addon:On("SPELL_TEXT_UPDATE", function(self)
    self.spellTextUpdates = (self.spellTextUpdates or 0) + 1
end)

local function playerBank()
    local banks = type(Enum) == "table" and Enum.SpellBookSpellBank
    if type(banks) == "table" and isNumber(banks.Player) then
        return banks.Player
    end
end

-- Nil cost is ambiguous under GetSpellPowerCost's contract.
local function returnedNothing(result)
    return result.status == "not_collected" and type(result.values) == "table"
        and result.values[1] == nil
end

-- A function missing at runtime is probed once; later calls reuse that state instead of repeating it per spell.
local function newProbe(self, missing)
    return function(api, ...)
        local known = missing[api]
        if known then
            return { status = known.status, reason = known.reason, api = api }
        end
        local result = self:Probe(api, ...)
        if result.status == "unsupported" then missing[api] = result end
        return result
    end
end

local function castLabel(self, tooltip)
    local data = self:Val(tooltip)
    if not data then return end
    local function token(key)
        local ok, value = self:Sanitize(_G[key])
        if ok and type(value) == "string" and value ~= "" then return value end
    end
    local instant = token("SPELL_CAST_TIME_INSTANT")
    local instantNoMana = token("SPELL_CAST_TIME_INSTANT_NO_MANA")
    local channel = token("SPELL_CAST_CHANNELED")
    local nextSwing = token("SPELL_ON_NEXT_SWING")
    local nextSwingNoMana = token("SPELL_ON_NEXT_SWING_NO_MANA")
    local found
    for index, line in ipairs(data.lines) do
        -- Skip the name and stop at typed descriptions. The cast label can share the cost line.
        if type(line) == "table" and line.type == 34 then break end
        if index > 1 and type(line) == "table" and (line.type == 0 or line.type == nil) then
            for _, side in ipairs({ "leftText", "rightText" }) do
                local text = line[side]
                if type(text) == "string" and text ~= "" then
                    text = self:Clean(text)
                    if text == channel then return "channeled" end
                    if text == nextSwing or text == nextSwingNoMana then found = "next melee" end
                    if text == instant or text == instantNoMana then found = "instant" end
                end
            end
        end
    end
    return found
end

local function readSpellFields(self, probe, entry)
    local id = entry.spellID
    entry.info = probe("C_Spell.GetSpellInfo", id)
    local info = self:Val(entry.info)
    if type(info) == "table" then
        -- Forever 1.60.1 instant ranged shots can return negative castTime (e.g. floor(-1000000 / haste));
        -- read the spell tooltip for any castTime <= 0 on active spells to resolve instant / next melee / channeled.
        if type(info.castTime) == "number" and info.castTime <= 0 and entry.passive == false then
            entry.castTooltip = self:ReadTooltipLines("C_TooltipInfo.GetSpellByID", id)
            entry.castLabel = castLabel(self, entry.castTooltip)
        end
        if info.minRange == 0 and info.maxRange == 0 then
            entry.hasRange = probe("C_Spell.SpellHasRange", id)
        end
    end
    entry.level = probe("C_Spell.GetSpellLevelLearned", id)
    entry.cost = probe("C_Spell.GetSpellPowerCost", id)
    if entry.passive == true and returnedNothing(entry.cost) then
        entry.cost.status = "empty"
        entry.cost.reason = "passive spell; API returned no cost"
    end
    entry.description = self:ReadSpellDescription(id, probe)
end

-- Unique, learned, player-bank spells in spellbook order. Counts everything it does not list.
local function listSpells(self, section, bank)
    local count = self:Read(section, "numSkillLines", "C_SpellBook.GetNumSpellBookSkillLines")
    local counts = { slotsRead = 0, unreadable = 0, future = 0, nonSpell = 0, offSpec = 0, duplicates = 0 }
    section.counts = counts
    local list, seen = {}, {}
    if not isNumber(count) or count < 0 or count ~= math.floor(count) then
        return nil -- unusable count: the list is unknown, not empty
    end
    section.lineErrors = {}
    section.slotErrors = {}
    for index = 1, count do
        local info = self:Probe("C_SpellBook.GetSpellBookSkillLineInfo", index)
        local line = self:Val(info)
        if type(line) ~= "table" then
            section.lineErrors[#section.lineErrors + 1] = { index = index, info = info }
        elseif line.shouldHide ~= true and line.offSpecID == nil then
            local offset, size = line.itemIndexOffset, line.numSpellBookItems
            if isNumber(offset) and isNumber(size) and offset >= 0 and size >= 0 then
                for slot = offset + 1, offset + size do
                    counts.slotsRead = counts.slotsRead + 1
                    local result = self:ProbeSpellBookItemInfo(slot, bank)
                    local item = self:Val(result)
                    if type(item) ~= "table" then
                        counts.unreadable = counts.unreadable + 1
                        section.slotErrors[#section.slotErrors + 1] = { slot = slot, result = result }
                    elseif item.itemType == ITEM_FUTURE then
                        counts.future = counts.future + 1
                    elseif item.isOffSpec == true then
                        counts.offSpec = counts.offSpec + 1
                    elseif item.itemType ~= ITEM_SPELL or not isNumber(item.spellID)
                        or item.itemType == ITEM_FLYOUT or item.itemType == ITEM_PET_ACTION then
                        counts.nonSpell = counts.nonSpell + 1
                    elseif seen[item.spellID] then
                        counts.duplicates = counts.duplicates + 1
                    else
                        seen[item.spellID] = true
                        list[#list + 1] = {
                            spellID = item.spellID,
                            name = type(item.name) == "string" and item.name or nil,
                            passive = item.isPassive,
                            lineName = type(line.name) == "string" and line.name or nil,
                        }
                    end
                end
            else
                section.lineErrors[#section.lineErrors + 1] = {
                    index = index,
                    info = self:State("error", "skill line has unusable itemIndexOffset/numSpellBookItems"),
                }
            end
        end
    end
    return list
end

-- Description text with colour escapes and newlines removed, cut after DESC_MAX characters (not bytes, which would
-- leave Korean, Chinese and Russian clients a third to a half of the text). Second value: whether it was cut.
local function clip(self, text)
    if type(text) ~= "string" then return "<error: description is not text>", true end
    local clean = self:Clean(text)
    if #clean <= DESC_MAX then return clean, false end
    local count, cut = 0, nil
    for position in clean:gmatch("()[^\128-\191]") do
        count = count + 1
        if count == DESC_MAX + 1 then cut = position - 1 end
    end
    if not cut then return clean, false end
    return clean:sub(1, cut) .. "... (truncated, original length " .. count .. " characters)", true
end

local function castText(self, entry, castTime)
    if type(castTime) ~= "number" then
        return "<not_collected: unknown cast time, raw " .. self:Fmt(castTime) .. ">"
    elseif castTime > 0 then
        return tostring(castTime / 1000) .. " s"
    elseif entry.passive == true then
        return "passive"
    elseif entry.castLabel then
        if castTime < 0 then
            return entry.castLabel .. " (raw castTime " .. self:Fmt(castTime) .. ")"
        end
        return entry.castLabel
    elseif castTime < 0 then
        return "<not_collected: unknown cast time, raw " .. self:Fmt(castTime) .. ">"
    end
    return "<not_collected: cast type unknown, API returned 0>"
end

local function rangeText(self, entry, info)
    local min, max = info.minRange, info.maxRange
    if min == 0 and max == 0 then
        local hasRange = self:Val(entry.hasRange)
        if hasRange == false then return "<empty: no range reported>" end
        if hasRange == true then return "<not_collected: distance unknown, SpellHasRange=true and bounds 0–0>" end
        return self:Describe(entry.hasRange) or "<not_collected: range unknown, API returned 0–0>"
    elseif type(min) == "number" and type(max) == "number" and min >= 0 and max >= min then
        return min .. "–" .. max
    end
    return "<not_collected: invalid range, raw " .. self:Fmt(min) .. "–" .. self:Fmt(max) .. ">"
end

-- Common token fallbacks use the 70790 PowerTypeConstantsDocumentation.lua enumeration.
local POWER = { [0] = "MANA", "RAGE", "FOCUS", "ENERGY", "COMBO_POINTS", "RUNES", "RUNIC_POWER", [10] = "ALTERNATE" }

local function costEntry(self, entry)
    if type(entry) ~= "table" then return self:Fmt(entry) end
    local name, cost = entry.name, entry.cost
    local hasName = type(name) == "string" and name ~= ""
    local power = hasName and self:Clean(name) or POWER[entry.type]
    local used, text = {}, {}
    if type(cost) == "number" and power then
        text[#text + 1] = cost .. " " .. power
        used.name, used.cost = hasName or nil, true
        used.type = POWER[entry.type] == power
    end
    local function number(key, prefix, suffix, redundant)
        local value = entry[key]
        if type(value) == "number" then
            if value ~= redundant then text[#text + 1] = prefix .. value .. suffix end
            used[key] = true
        end
    end
    number("minCost", "min ", "", cost)
    number("costPercent", "", "% base", 0)
    number("costPerSec", "", "% base/s", 0)
    local aura = entry.requiredAuraID
    if type(aura) == "number" and aura >= 0 then
        local hasAura = entry.hasRequiredAura
        if aura > 0 then
            local state = hasAura == true and " (present)" or hasAura == false and " (absent)" or ""
            text[#text + 1] = "aura " .. aura .. state
        end
        used.requiredAuraID = true
        used.hasRequiredAura = (aura > 0 and type(hasAura) == "boolean") or (aura == 0 and hasAura == false)
    end
    local extra = {}
    for key, value in pairs(entry) do
        if not used[key] then extra[#extra + 1] = self:Fmt(key) .. "=" .. self:Fmt(value) end
    end
    table.sort(extra)
    if #extra > 0 then text[#text + 1] = "{" .. table.concat(extra, ", ") .. "}" end
    return #text > 0 and table.concat(text, ", ") or "{}"
end

local function costText(self, result, passive)
    if passive == true and type(result) == "table" and result.status == "empty"
        and result.reason == "passive spell; API returned no cost" then
        return "none (passive)"
    end
    if returnedNothing(result) then return "<not_collected: no cost data returned>" end
    local tag = self:Describe(result)
    if tag then return tag end
    local costs = self:Val(result)
    if type(costs) ~= "table" then return "<error: unexpected cost data " .. self:Fmt(costs) .. ">" end
    if not next(costs) then return "<empty: no cost entries returned>" end
    local parts, extra = {}, {}
    for index, entry in ipairs(costs) do parts[index] = costEntry(self, entry) end
    for key, entry in pairs(costs) do
        if type(key) ~= "number" or parts[key] == nil then
            extra[#extra + 1] = self:Fmt(key) .. "=" .. self:Fmt(entry)
        end
    end
    table.sort(extra)
    if #extra > 0 then parts[#parts + 1] = "{" .. table.concat(extra, ", ") .. "}" end
    return table.concat(parts, " / ")
end

local function learnedText(self, result)
    local tag = self:Describe(result)
    if tag then return tag end
    local level = self:Val(result)
    if type(level) == "number" and level > 0 then return tostring(level) end
    return "<not_collected: learned level unknown, raw " .. self:Fmt(level) .. ">"
end

Addon:RegisterCollector("spelldetails", function(self, report)
    local full = self:IsDetailFull("spelldetails")
    local limit = full and FULL_SPELLS or COMPACT_SPELLS
    local section = {
        detail = full and "full" or "summary",
        limit = limit,
        textUpdates = self.spellTextUpdates or 0,
    }
    local missing = {}
    local probe = newProbe(self, missing)

    local bank = playerBank()
    if not bank then
        section.bank = self:State("unsupported", "Enum.SpellBookSpellBank.Player unavailable at runtime")
    else
        local list = listSpells(self, section, bank)
        if list then
            section.spellTotal = #list
            section.spells = {}
            local activeCount = 0
            for _, entry in ipairs(list) do
                if not entry.passive then activeCount = activeCount + 1 end
            end
            section.activeTotal, section.passiveTotal = activeCount, #list - activeCount
            if not full then
                -- Compact mode: active spells first (spellbook order kept inside each group), passives only fill
                -- what is left of the limit. Full mode keeps the plain spellbook order.
                local ordered = {}
                for _, entry in ipairs(list) do
                    if not entry.passive then ordered[#ordered + 1] = entry end
                end
                for _, entry in ipairs(list) do
                    if entry.passive then ordered[#ordered + 1] = entry end
                end
                list = ordered
            end
            for index = 1, math.min(#list, limit) do
                local entry = list[index]
                readSpellFields(self, probe, entry)
                section.spells[index] = entry
            end
            section.spellsTruncated = #list > limit
        end
    end

    section.items = self:CollectEquipmentDetails(report)
    section.unsupported = {}
    for api in pairs(missing) do section.unsupported[#section.unsupported + 1] = api end
    table.sort(section.unsupported)
    return section
end, function(self, section, out, report)
    local sections = report and report.options and report.options.sections
    local options = sections and sections.spelldetails
    local full = (options and options.detail or section.detail) == "full"
    local seenDescriptions = {}
    if #(section.unsupported or {}) > 0 then
        out:Add("Unsupported spell fields: " .. table.concat(section.unsupported, ", "))
    end

    -- Spells
    out:Add("")
    out:Add("### Spell details")
    if section.bank then
        out:State("Spellbook", section.bank)
    elseif Addon:Describe(section.numSkillLines) then
        out:Add("Spellbook: " .. Addon:Describe(section.numSkillLines))
    elseif not section.spells then
        out:Add("Spellbook: <error: unexpected skill line count " .. self:Fmt(self:Val(section.numSkillLines)) .. ">")
    else
        local c = section.counts or {}
        out:Add("Unique spells: " .. section.spellTotal .. " (slots read: " .. (c.slotsRead or 0)
            .. ", duplicate IDs: " .. (c.duplicates or 0) .. ", unlearned: " .. (c.future or 0)
            .. ", non-spell entries: " .. (c.nonSpell or 0) .. ", off-spec: " .. (c.offSpec or 0)
            .. ", unreadable slots: " .. (c.unreadable or 0)
            .. ", unreadable skill lines: " .. #(section.lineErrors or {}) .. ")")
        local shown = #section.spells
        local gaps = (c.unreadable or 0) + #(section.lineErrors or {})
        local marker = "complete"
        if section.spellsTruncated then
            marker = "truncated"
        elseif gaps > 0 then
            marker = "incomplete, unreadable slots or skill lines: " .. gaps
        end
        out:Add("Shown: " .. shown .. " / " .. section.spellTotal .. " (" .. marker .. ")")
        if section.activeTotal then
            local activeShown = 0
            for _, entry in ipairs(section.spells) do
                if not entry.passive then activeShown = activeShown + 1 end
            end
            out:Add("Active spells: " .. section.activeTotal .. " / passive spells: " .. (section.passiveTotal or 0)
                .. ". Shown: " .. activeShown .. " active, " .. (shown - activeShown) .. " passive"
                .. (full and "" or " (summary prioritizes active spells)"))
        end
        for _, entry in ipairs(section.spells) do
            local name = entry.name and entry.name ~= "" and self:Clean(entry.name)
                or "<not_collected: name unavailable>"
            local head = "- " .. name .. " (id=" .. entry.spellID .. (entry.passive and ", passive" or "")
                .. (entry.lineName and (", " .. self:Clean(entry.lineName)) or "") .. ")"
            local parts = {}
            local info = self:Val(entry.info)
            if entry.info.status ~= "unsupported" then -- unsupported APIs are listed once in the header
                if self:Describe(entry.info) then
                    parts[#parts + 1] = "info=" .. self:Describe(entry.info)
                elseif type(info) == "table" then
                    parts[#parts + 1] = "cast=" .. castText(self, entry, info.castTime)
                    parts[#parts + 1] = "range=" .. rangeText(self, entry, info)
                else
                    parts[#parts + 1] = "info=<error: unexpected spell info shape>"
                end
            end
            if entry.cost.status ~= "unsupported" then
                parts[#parts + 1] = "cost=" .. costText(self, entry.cost, entry.passive)
            end
            if entry.level.status ~= "unsupported" then
                parts[#parts + 1] = "learned level=" .. learnedText(self, entry.level)
            end
            local desc = entry.description
            local descTag = self:Describe(desc)
            if not full and descTag and desc.status ~= "unsupported" then
                parts[#parts + 1] = "description=" .. descTag
            end
            out:Add(head .. (#parts > 0 and (" " .. table.concat(parts, ", ")) or ""))
            if full and desc.status ~= "unsupported" then
                local text = self:Val(desc)
                local body, cut = descTag, true
                if not descTag then body, cut = clip(self, text) end
                out:Add("    Description: " .. body)
                if not cut then
                    seenDescriptions[entry.spellID] = { text = text, label = "Spellbook" }
                end
            end
        end
        for _, bad in ipairs(section.lineErrors or {}) do
            out:Add("- Skill line " .. bad.index .. ": " .. (self:Describe(bad.info) or "<error: unexpected shape>"))
        end
    end

    self:RenderEquipmentDetails(section.items, out, full, report, seenDescriptions)
end)
