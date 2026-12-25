local _, Addon = ...

-- ClassState section: stance/form list, mana pool, combo points, stealth, weapon enchants, totems, tracking.
-- Read-only. Nothing here casts, shapeshifts, destroys a totem, changes tracking or cancels an enchant.
--
-- Evidence. Paths are under references/upstream/Interface/AddOns/ ("R:") unless marked CACHE.
--
--  In R: (grepped, cited as file:line)
--   * UnitClassBase(unit) -> classFilename, classID (MayReturnNothing, may be secret):
--     R:Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:930. Same read as Pet.lua.
--   * UnitExists :1192, UnitPower(unit, powerType) :2732, UnitPowerMax(unit, powerType) :2801,
--     UnitPowerType(unit) -> powerType, token, ... :2859 (UnitDocumentation.lua). Character.lua reads the same trio.
--   * Enum.PowerType.Mana = 0, ComboPoints = 4: PowerTypeConstantsDocumentation.lua:25,29. Never hardcoded here;
--     the enum is read at runtime. Mana read call site: Blizzard_UIPanels_Game/Camelot/PaperDollFrame.lua:1239
--     (UnitPowerMax("player", Enum.PowerType.Mana) <= 0 means "no mana pool").
--   * GetComboPoints(unit, target) -> number: UnitDocumentation.lua:91 (SecretWhenUnitPowerRestricted).
--     Call site "GetComboPoints('player','target')": CACHE Blizzard_UnitFrame/Camelot/ComboFrame.lua:101.
--     The declaration says nothing about "no target", so UnitExists("target") is checked first and a missing target
--     is reported as such instead of calling the API (its 0 would read as "0 points").
--   * IsStealthed() -> bool: PlayerScriptDocumentation.lua:1489. Declaration only: no UI call site was found, so it is
--     not known whether Forever's druid Prowl counts. No separate prowl read exists in the source.
--   * GetShapeshiftForm() ~= 0 means "currently in a form": Blizzard_UIPanels_Game/Camelot/PaperDollFrameStats.lua:683.
--     That call site is the only evidence for the return meaning (no declaration was found).
--   * C_Item.GetWeaponEnchantInfo(weaponSlot) -> table of WeaponEnchantInfo: ItemDocumentation.lua:1141
--     (struct :1968: hasEnchant, enchantType, timeLeft, charges, enchantID, enchantIconID). It is NOT the old
--     multi-return global. Call site iterating `pairs(Enum.WeaponSlot)` and `pairs(enchants)`:
--     Blizzard_BuffFrame/BuffFrame.lua:765-766. UI divides timeLeft by 1000 before use (:774-775) -> raw value is
--     milliseconds per the UI; seconds below are derived from that single call site.
--   * Enum.WeaponSlot MainHand=0 OffHand=1 Ranged=2: ItemConstantsDocumentation.lua:819-828.
--     Enum.ItemEnchantType None=0 Permanent=1 Temporary=2 Imbue=3: ItemConstantsDocumentation.lua:382-392.
--   * C_Minimap.GetNumTrackingTypes() / GetTrackingInfo(index) loops: Blizzard_Minimap/Mainline/Minimap.lua:741,756,758
--     and :895-899. Fields used by the UI: name :786, texture :790, active :899, type :806, subType :761-763,
--     spellID :789. GetTrackingFilter(index) -> {spellID, filterID}: Minimap.lua:620,625,742 (the UI treats a type as
--     displayable when filter.filterID is optional or filter.spellID is set, :619-626). The UI notes the tracking
--     values are unavailable until MINIMAP_UPDATE_TRACKING / SPELLS_CHANGED have fired (:894).
--     Mainline file: Forever/Camelot use is not proven (docs/collection-expansion-research.md section 5, row 05).
--   * GetTime :SystemTimeDocumentation.lua:57; GetServerTime :30; C_Spell.GetSpellName :SpellDocumentation.lua:518.
--
--  UNVERIFIED (NOT in references/upstream; only in the research cache dev/.tools/forever-research/, same pinned
--  commit eac30af, research doc section 5 "U"). Probe reports "unsupported" when the global is absent:
--   * GetNumShapeshiftForms(), GetShapeshiftFormInfo(i) -> texture, isActive, isCastable, spellID,
--     GetShapeshiftFormCooldown(i) -> start, duration, enable:
--     CACHE Blizzard_ActionBar/Shared/StanceBar.lua:31,62,70,80 (return order from the call site only;
--     file header line 2 says "Shapsfit,Auras,Aspects").
--   * GetNumTotemSlots() -> numSlots, GetTotemInfo(slot) -> haveTotem, totemName, startTime, duration, icon, modRate,
--     spellID (MayReturnNothing, SecretWhenTotemSlotSecret), GetTotemTimeLeft(slot) -> number|nil:
--     CACHE Blizzard_APIDocumentationGenerated/TotemDocumentation.lua:20,59-80,82-96;
--     CACHE Blizzard_UnitFrame/Mainline/TotemFrame.lua:29-31,71. GetTotemDuration returns a LuaDurationObject and is
--     deliberately not called.
--   * C_Minimap.GetNumTrackingTypes / GetTrackingInfo / GetTrackingFilter declarations and the
--     MinimapScriptTrackingInfo / MinimapScriptTrackingFilter structs:
--     CACHE Blizzard_APIDocumentationGenerated/MinimapDocumentation.lua:61,88,103,299-319.
--
-- Class is recorded as context only. Every API is still called for every class (Forever reworked classes);
-- only a real zero / haveTotem=false / empty list becomes <empty>. Buff-based aspects/auras appear under Auras.

local MAX_FORMS, MAX_TOTEM_SLOTS, MAX_TRACKING, MAX_WEAPON_SLOTS, MAX_ENCHANTS = 20, 12, 60, 8, 10

local function isCount(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

-- Enum.<group>.<name> as a number, else nil (the enum is read at runtime, never hardcoded).
local function enumMember(group, name)
    if type(Enum) == "table" and type(Enum[group]) == "table" and type(Enum[group][name]) == "number" then
        return Enum[group][name]
    end
end

local function enumName(group, value)
    if type(Enum) ~= "table" or type(Enum[group]) ~= "table" then return nil end
    for name, member in pairs(Enum[group]) do
        if member == value and type(name) == "string" then return name end
    end
end

local function unsupported(self, reason, api)
    local state = self:State("unsupported", reason)
    state.api = api
    return state
end

-- ---------------------------------------------------------------------------------------------------------------
-- Collection

local function collectForms(self, section)
    local forms = { entries = {} }
    section.forms = forms
    forms.count = self:Probe("GetNumShapeshiftForms")
    forms.current = self:Probe("GetShapeshiftForm")
    local count = self:Val(forms.count)
    if forms.count.status ~= "ok" then
        forms.traversal = self:State("not_collected", "form count unavailable; forms not listed")
    elseif not isCount(count) then
        forms.traversal = self:State("error", "unexpected form count; forms not listed")
    elseif count == 0 then
        forms.traversal = self:State("empty",
            "GetNumShapeshiftForms returned 0: no stance/form entry now (buff-based aspects/auras appear under Auras)")
    else
        forms.total = count
        forms.complete = count <= MAX_FORMS
        forms.truncated = not forms.complete or nil
        for index = 1, math.min(count, MAX_FORMS) do
            local entry = {
                index = index,
                info = self:Probe("GetShapeshiftFormInfo", index),
                cooldown = self:Probe("GetShapeshiftFormCooldown", index),
            }
            local spellID = self:Val(entry.info, 4)
            if type(spellID) == "number" then
                entry.spellName = self:Probe("C_Spell.GetSpellName", spellID)
            end
            forms.entries[#forms.entries + 1] = entry
        end
    end
end

local function collectPower(self, section)
    local power = {}
    section.power = power
    local mana = enumMember("PowerType", "Mana")
    local primary = self:Read(power, "primary", "UnitPowerType", "player")
    if type(primary) == "number" and primary ~= mana then
        power.primaryCurrent = self:Probe("UnitPower", "player", primary)
        power.primaryMax = self:Probe("UnitPowerMax", "player", primary)
    end
    if not mana then
        power.state = unsupported(self, "Enum.PowerType.Mana unavailable; mana pool not read", "Enum.PowerType.Mana")
        return
    end
    power.manaType = mana
    power.mana = self:Probe("UnitPower", "player", mana)
    power.manaMax = self:Probe("UnitPowerMax", "player", mana)
end

local function collectCombo(self, section)
    local combo = {}
    section.combo = combo
    local comboType = enumMember("PowerType", "ComboPoints")
    if not comboType then
        combo.state = unsupported(self, "Enum.PowerType.ComboPoints unavailable; combo points not read",
            "Enum.PowerType.ComboPoints")
        return
    end
    combo.max = self:Probe("UnitPowerMax", "player", comboType)
    combo.targetExists = self:Probe("UnitExists", "target")
    local max, targetExists = self:Val(combo.max), self:Val(combo.targetExists)
    if combo.max.status ~= "ok" then
        combo.state = self:State("not_collected", "combo point maximum unreadable; GetComboPoints not called")
    elseif type(max) ~= "number" then
        combo.state = self:State("error", "unexpected combo point maximum; GetComboPoints not called")
    elseif max <= 0 then
        combo.state = self:State("empty", "UnitPowerMax(ComboPoints) is 0: no combo point resource right now")
    elseif combo.targetExists.status ~= "ok" then
        combo.state = self:State("not_collected", "target existence unreadable; GetComboPoints not called")
    elseif targetExists ~= true then
        combo.state = self:State("empty", "no target: GetComboPoints not called (a 0 would be ambiguous)")
    else
        combo.points = self:Probe("GetComboPoints", "player", "target")
    end
end

local function collectWeapon(self, section)
    local weapon = { slots = {} }
    section.weapon = weapon
    local enum = type(Enum) == "table" and Enum.WeaponSlot
    if type(enum) ~= "table" then
        weapon.state = unsupported(self, "Enum.WeaponSlot unavailable; weapon enchants not read", "Enum.WeaponSlot")
        return
    end
    local list = {}
    for name, value in pairs(enum) do
        if type(name) == "string" and isCount(value) then list[#list + 1] = { name = name, slot = value } end
    end
    table.sort(list, function(a, b) return a.slot < b.slot end)
    if #list == 0 then
        weapon.state = self:State("not_collected", "Enum.WeaponSlot has no readable members")
        return
    end
    weapon.total = #list
    weapon.complete = #list <= MAX_WEAPON_SLOTS
    weapon.truncated = not weapon.complete or nil
    weapon.permanentType = enumMember("ItemEnchantType", "Permanent")
    for index = 1, math.min(#list, MAX_WEAPON_SLOTS) do
        local item = list[index]
        item.info = self:Probe("C_Item.GetWeaponEnchantInfo", item.slot)
        weapon.slots[#weapon.slots + 1] = item
    end
end

local function collectTotems(self, section)
    local totems = { entries = {} }
    section.totems = totems
    totems.slots = self:Probe("GetNumTotemSlots")
    local slots = self:Val(totems.slots)
    if totems.slots.status ~= "ok" then
        totems.traversal = self:State("not_collected", "totem slot count unavailable; slots not listed")
    elseif not isCount(slots) then
        totems.traversal = self:State("error", "unexpected totem slot count; slots not listed")
    elseif slots == 0 then
        totems.traversal = self:State("empty", "GetNumTotemSlots returned 0: no totem slots")
    else
        totems.total = slots
        totems.complete = slots <= MAX_TOTEM_SLOTS
        totems.truncated = not totems.complete or nil
        for slot = 1, math.min(slots, MAX_TOTEM_SLOTS) do
            local entry = { slot = slot, info = self:Probe("GetTotemInfo", slot) }
            -- Time left is only read for a slot that reports a totem.
            if self:Val(entry.info, 1) == true then
                entry.timeLeft = self:Probe("GetTotemTimeLeft", slot)
            end
            totems.entries[#totems.entries + 1] = entry
        end
    end
end

local function collectTracking(self, section)
    local tracking = { entries = {} }
    section.tracking = tracking
    tracking.count = self:Probe("C_Minimap.GetNumTrackingTypes")
    local count = self:Val(tracking.count)
    if tracking.count.status ~= "ok" then
        tracking.traversal = self:State("not_collected", "tracking type count unavailable; types not listed")
        return
    elseif not isCount(count) then
        tracking.traversal = self:State("error", "unexpected tracking type count; types not listed")
        return
    elseif count == 0 then
        tracking.traversal = self:State("empty", "GetNumTrackingTypes returned 0: no tracking types")
        return
    end
    tracking.total = count
    tracking.complete = count <= MAX_TRACKING
    tracking.truncated = not tracking.complete or nil
    local active, unreadable = 0, 0
    for index = 1, math.min(count, MAX_TRACKING) do
        local entry = {
            index = index,
            info = self:Probe("C_Minimap.GetTrackingInfo", index),
            filter = self:Probe("C_Minimap.GetTrackingFilter", index),
        }
        local info = self:Val(entry.info)
        if type(info) ~= "table" or type(info.active) ~= "boolean" then
            unreadable = unreadable + 1
        elseif info.active == true then
            active = active + 1
        end
        tracking.entries[#tracking.entries + 1] = entry
    end
    tracking.activeCount, tracking.unreadable = active, unreadable
    if active == 0 then
        if unreadable == 0 and tracking.complete then
            tracking.activeState = self:State("empty", "all " .. count .. " tracking types read; none active")
        else
            tracking.activeState = self:State("not_collected", "no active type among the readable ones, but "
                .. unreadable .. " unreadable" .. (tracking.complete and "" or " and the list is truncated")
                .. "; NOT proof of none")
        end
    end
end

Addon:RegisterCollector("classstate", function(self)
    local section = {
        scope = "momentary snapshot of the player at capture time (current form, target, equipped weapons, placed "
            .. "totems, active tracking); not persisted and not a statement about other forms or specs",
        capturedAt = self:Timestamp(),
        time = self:Probe("GetTime"),
        class = self:Probe("UnitClassBase", "player"),
    }
    collectForms(self, section)
    collectPower(self, section)
    collectCombo(self, section)
    section.stealth = self:Probe("IsStealthed")
    collectWeapon(self, section)
    collectTotems(self, section)
    collectTracking(self, section)
    return section
end, function(self, section, out, report)
    local now = self:Val(section.time)
    local character = report and report.sections and report.sections.character
    if character and (character.disabled or (character.status and character.status ~= "ok")) then character = nil end
    local vitals = character and character.vitals
    local class, classID = self:Val(section.class), self:Val(section.class, 2)
    local otherClass = character and character.id and character.id.class
    if type(class) ~= "string" or class ~= self:Val(otherClass, 2)
        or type(classID) ~= "number" or classID ~= self:Val(otherClass, 3) then
        out:Result("Player class", section.class, function(value, values)
            return self:Fmt(value) .. " (classID " .. self:Fmt(values[2]) .. ")"
        end)
    end

    -- Forms ---------------------------------------------------------------------------------------------------
    local forms = section.forms
    -- Form index 0 means no active form (PaperDollFrameStats.lua:683).
    out:Add("### Stances and forms")
    out:Result("Form count", forms.count)
    out:Result("Current form index (0 = no active form)", forms.current)
    if forms.traversal then
        out:State("Forms", forms.traversal)
    end
    for _, entry in ipairs(forms.entries) do
        local tag = self:Describe(entry.info)
        local head = "- Form " .. entry.index .. ": "
        if tag then
            out:Add(head .. tag)
        else
            local v = entry.info.values
            local nameTag = entry.spellName and self:Describe(entry.spellName)
            local name = entry.spellName and not nameTag and self:Fmt(self:Val(entry.spellName)) or nameTag or "?"
            local cd = self:Describe(entry.cooldown)
            local cdText
            if cd then
                cdText = cd
            else
                local c = entry.cooldown.values
                cdText = "start=" .. self:Fmt(c[1]) .. " duration=" .. self:Fmt(c[2]) .. " enable=" .. self:Fmt(c[3])
                -- StanceBar.lua:80 -> CooldownFrame_Set (Cooldown.lua:2): disabled/zero-start timers are cleared.
                if c[3] and c[3] ~= 0 and type(c[1]) == "number" and c[1] > 0 and type(c[2]) == "number"
                    and c[2] > 0 and type(now) == "number" then
                    cdText = cdText .. " | remaining ~" .. math.max(0, math.floor(c[1] + c[2] - now + 0.5)) .. "s"
                end
            end
            out:Add(head .. name .. " (spellID " .. self:Fmt(v[4]) .. ") active=" .. self:Fmt(v[2]) .. " usable="
                .. self:Fmt(v[3]) .. " | Cooldown at capture: " .. cdText)
        end
    end
    if forms.total and not forms.complete then
        out:Add("(Truncated: " .. #forms.entries .. "/" .. forms.total .. " forms read)")
    end

    -- Power ---------------------------------------------------------------------------------------------------
    local power = section.power
    local primary, token = self:Val(power.primary), self:Val(power.primary, 2)
    local mana, manaMax = self:Val(power.mana), self:Val(power.manaMax)
    local sameType = vitals and type(primary) == "number" and primary == self:Val(vitals.powerType)
    local duplicateType = sameType and type(token) == "string" and token == self:Val(vitals.powerType, 2)
    local duplicateMana = sameType and primary == power.manaType and type(mana) == "number"
        and mana == self:Val(vitals.power) and type(manaMax) == "number" and manaMax > 0
        and manaMax == self:Val(vitals.powerMax)
    local showPrimaryPool = power.primaryCurrent ~= nil
    if showPrimaryPool and sameType then
        local current, maximum = self:Val(power.primaryCurrent), self:Val(power.primaryMax)
        showPrimaryPool = type(current) ~= "number" or current ~= self:Val(vitals.power)
            or type(maximum) ~= "number" or maximum ~= self:Val(vitals.powerMax)
    end
    if power.state or not duplicateMana or not duplicateType or showPrimaryPool then
        out:Add("### Resources")
        if not duplicateType then
            out:Result("Primary resource", power.primary, function(value, values)
                return self:Fmt(values[2]) .. " (powerType " .. self:Fmt(value) .. ")"
            end)
        end
        if showPrimaryPool then
            out:Result("Primary resource current", power.primaryCurrent)
            out:Result("Primary resource maximum", power.primaryMax)
        end
    end
    if power.state then
        out:State("Mana", power.state)
    elseif not duplicateMana then
        local curTag, maxTag = self:Describe(power.mana), self:Describe(power.manaMax)
        local label = type(primary) == "number" and primary ~= power.manaType and "Alternate mana" or "Mana"
        if curTag or maxTag then
            out:Add(label .. ": current=" .. (curTag or self:Fmt(mana)) .. " max=" .. (maxTag or self:Fmt(manaMax)))
        elseif manaMax == 0 and mana == 0 then
            out:Add(label .. ": <empty: no mana pool (max mana is 0)>")
        else
            out:Add(label .. ": " .. self:Fmt(mana) .. " / " .. self:Fmt(manaMax))
        end
    end

    -- Combo points / stealth ----------------------------------------------------------------------------------
    local combo = section.combo
    out:Add("### Combo points and stealth")
    if combo.state then
        out:State("Combo points", combo.state)
    else
        out:Result("Combo points on current target", combo.points)
        out:Result("Maximum combo points", combo.max)
    end
    out:Result("Stealthed", section.stealth)

    -- Weapon enchants -----------------------------------------------------------------------------------------
    local weapon = section.weapon
    out:Add("### Weapon enchants")
    local noTemporaryEnchants = weapon.complete and #weapon.slots > 0
    local hasPermanent = false
    for _, item in ipairs(weapon.slots) do
        local list = self:Val(item.info)
        if type(list) ~= "table" then
            noTemporaryEnchants = false
            break
        end
        for _, enchant in pairs(list) do
            if type(enchant) ~= "table" then
                noTemporaryEnchants = false
            elseif enchant.hasEnchant == true and weapon.permanentType
                and enchant.enchantType == weapon.permanentType then
                hasPermanent = true
            elseif enchant.hasEnchant ~= false then
                noTemporaryEnchants = false
            end
        end
    end
    if noTemporaryEnchants then
        out:Add("Temporary enchants: <empty: none on " .. #weapon.slots .. " weapon slots>")
    end
    if weapon.state then
        out:State("Weapon enchants", weapon.state)
    elseif not noTemporaryEnchants or hasPermanent then
        for _, item in ipairs(weapon.slots) do
            local label = "- " .. item.name .. " (slot " .. item.slot .. ")"
            local tag = self:Describe(item.info)
            local list = self:Val(item.info)
            if tag then
                out:Add(label .. ": " .. tag)
            elseif type(list) ~= "table" then
                out:Add(label .. ": <error: unexpected return type " .. type(list) .. " [C_Item.GetWeaponEnchantInfo]>")
            else
                local keys = {}
                for key in pairs(list) do keys[#keys + 1] = key end
                table.sort(keys, function(a, b)
                    if type(a) == type(b) then return a < b end
                    return type(a) < type(b)
                end)
                if #keys == 0 and not noTemporaryEnchants then
                    out:Add(label .. ": <empty: API returned no enchant entries>")
                end
                for position, key in ipairs(keys) do
                    local enchant = list[key]
                    if position > MAX_ENCHANTS then
                        out:Add(label .. ": (Truncated: " .. MAX_ENCHANTS .. "/" .. #keys .. " entries shown)")
                        break
                    elseif type(enchant) ~= "table" then
                        out:Add(label .. ": <error: unexpected enchant entry of type " .. type(enchant) .. ">")
                    elseif not noTemporaryEnchants or enchant.hasEnchant == true then
                        local seconds = type(enchant.timeLeft) == "number" and math.floor(enchant.timeLeft / 1000)
                        local typeName = enumName("ItemEnchantType", enchant.enchantType)
                        -- One C_Item.GetWeaponEnchantInfo(slot) call returned several entries (the UI loops over
                        -- them: BuffFrame.lua:766); this is not a second read of the same slot.
                        local entryLabel = #keys > 1
                            and (label .. " [entry " .. position .. "/" .. #keys .. "]") or label
                        out:Add(entryLabel .. ": hasEnchant=" .. self:Fmt(enchant.hasEnchant) .. " enchantType="
                            .. self:Fmt(enchant.enchantType) .. (typeName and (" (" .. typeName .. ")") or "")
                            .. " enchantID=" .. self:Fmt(enchant.enchantID) .. " charges=" .. self:Fmt(enchant.charges)
                            .. " timeLeft(raw)=" .. self:Fmt(enchant.timeLeft)
                            .. (seconds and (" ≈" .. seconds .. "s") or "")
                            .. " iconID=" .. self:Fmt(enchant.enchantIconID))
                    end
                end
            end
        end
        if not weapon.complete then
            out:Add("(Truncated: " .. #weapon.slots .. "/" .. weapon.total .. " slots read)")
        end
    end

    -- Totems --------------------------------------------------------------------------------------------------
    local totems = section.totems
    out:Add("### Totems")
    local allEmptyTotems = totems.complete and #totems.entries > 0
    for _, entry in ipairs(totems.entries) do
        if self:Val(entry.info) ~= false then allEmptyTotems = false break end
    end
    if allEmptyTotems then
        out:Add("Totems: <empty: none placed in " .. #totems.entries .. " slots>")
    else
        out:Result("Totem slot count", totems.slots)
        if totems.traversal then
            out:State("Totems", totems.traversal)
        end
        local placed = 0
        for _, entry in ipairs(totems.entries) do
            local head = "- Slot " .. entry.slot .. ": "
            local tag = self:Describe(entry.info)
            if tag then
                if entry.info.status == "not_collected" then
                    tag = tag .. " (slot may be empty or data may be unavailable)"
                end
                out:Add(head .. tag)
            else
                local v = entry.info.values
                if v[1] == true then
                    placed = placed + 1
                    local left = entry.timeLeft
                        and (self:Describe(entry.timeLeft) or self:Fmt(self:Val(entry.timeLeft)))
                    out:Add(head .. self:Fmt(v[2]) .. " (spellID " .. self:Fmt(v[7]) .. ") startTime=" .. self:Fmt(v[3])
                        .. " duration=" .. self:Fmt(v[4]) .. " modRate=" .. self:Fmt(v[6])
                        .. " time left=" .. tostring(left))
                elseif v[1] == false then
                    out:Add(head .. "<empty: haveTotem=false>")
                else
                    out:Add(head .. "<error: unexpected haveTotem " .. self:Fmt(v[1]) .. ">")
                end
            end
        end
        if totems.total then
            out:Add("(Placed: " .. placed .. " / slots read: " .. #totems.entries .. " / total: " .. totems.total
                .. (totems.complete and ", complete)" or ", truncated)"))
        end
    end

    -- Tracking ------------------------------------------------------------------------------------------------
    local tracking = section.tracking
    out:Add("### Minimap tracking")
    out:Result("Tracking type count", tracking.count)
    if tracking.traversal then
        out:State("Tracking types", tracking.traversal)
    else
        if not tracking.complete then
            out:Add("Tracking list truncated: " .. #tracking.entries .. "/" .. tracking.total .. " types")
        end
        if tracking.activeState then out:State("Active tracking", tracking.activeState) end
        local spells, filters = {}, { active = 0, inactive = 0 }
        for _, entry in ipairs(tracking.entries) do
            local info, filter = self:Val(entry.info), self:Val(entry.filter)
            if type(info) ~= "table" or type(info.active) ~= "boolean" then
                out:Add("- [" .. entry.index .. "] " .. (self:Describe(entry.info)
                    or "<not_collected: invalid tracking type or active flag>"))
            else
                local name = self:Fmt(info.name)
                local filterSpell = type(filter) == "table" and filter.spellID or nil
                local state = info.active and "active" or "inactive"
                if (type(info.spellID) == "number" and info.spellID > 0)
                    or (type(filterSpell) == "number" and filterSpell > 0) then
                    spells[#spells + 1] = name .. " (" .. state .. ")"
                    if not filter then
                        out:Add("- " .. name .. " filter: " .. (self:Describe(entry.filter)
                            or "<error: invalid tracking filter>"))
                    end
                elseif type(filter) == "table" and type(filter.filterID) == "number" then
                    filters[state] = filters[state] + 1
                else
                    out:Add("- " .. name .. " (" .. state .. "): " .. (self:Describe(entry.filter)
                        or "<error: invalid tracking filter>"))
                end
            end
        end
        if #spells > 0 then
            out:Add("Spell-linked tracking (learned status unknown): " .. table.concat(spells, ", "))
        end
        if filters.active + filters.inactive > 0 then
            out:Add("UI filters: " .. filters.active .. " active, " .. filters.inactive .. " inactive")
        end
    end
end)
