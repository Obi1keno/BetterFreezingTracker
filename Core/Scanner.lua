-- ============================================================
-- Core/Scanner.lua — CDM discovery, hide hooks, aura scanning
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local HasAuraInstanceID = FT.Util.HasAuraInstanceID
local IsFreezingAura = FT.Util.IsFreezingAura

-- ============================================================
-- CDM FRAME DISCOVERY
-- Mirrors ArcUI's FindCDMFrameForCooldownID pattern
-- ============================================================

function FT:FindAllFreezingCDMFrames()
    local allChildren = {}
    for _, viewerName in ipairs(FT.CDM_VIEWER_NAMES) do
        local viewer = _G[viewerName]
        if viewer then
            local children = { viewer:GetChildren() }
            for _, child in ipairs(children) do
                allChildren[#allChildren + 1] = child
            end
        end
    end

    local found = {}
    local seen = {}

    -- FAST PATH: Match by known Shatter/Freezing cooldownID or spellID
    for _, child in ipairs(allChildren) do
        local cdID = child.cooldownID
        if not cdID and child.cooldownInfo then
            cdID = child.cooldownInfo.cooldownID
        end

        if cdID then
            local ok, match = pcall(function()
                return cdID == FT.SHATTER_CDM_COOLDOWN_ID or cdID == FT.SHATTER_SPELL_ID or cdID == FT.FREEZING_SPELL_ID
            end)
            if ok and match and not seen[child] then
                found[#found + 1] = child
                seen[child] = true
            end
        end
    end

    -- FALLBACK: Check auraInstanceID on each CDM child
    for _, child in ipairs(allChildren) do
        if not seen[child] and HasAuraInstanceID(child.auraInstanceID) then
            local auraDataUnit = child.auraDataUnit or "target"
            local ok, auraData = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, auraDataUnit, child.auraInstanceID)
            if ok and auraData and IsFreezingAura(auraData) then
                found[#found + 1] = child
                seen[child] = true
            end
        end
    end

    return found
end

-- Convenience wrapper: returns first match (for aura data reading)
function FT:FindFreezingCDMFrame()
    local frames = self:FindAllFreezingCDMFrames()
    return frames[1] or nil
end

-- ============================================================
-- CDM ICON HIDING (independent _arcHiddenByBar pattern)
-- Same approach as ArcUI_Core.lua:1086-1106
-- ============================================================

-- Install hooks on a CDM frame to keep it invisible via alpha
-- Uses SetAlpha(0) instead of Hide() so Blizzard still updates the frame's data
local function InstallHideHooks(cdmFrame)
    if cdmFrame._ftHooked then return end
    cdmFrame._ftHooked = true

    hooksecurefunc(cdmFrame, "Show", function(f)
        if f._ftForceHidden then
            f:SetAlpha(0)
        end
    end)

    hooksecurefunc(cdmFrame, "SetShown", function(f, shown)
        if shown and f._ftForceHidden then
            f:SetAlpha(0)
        end
    end)

    -- Prevent Blizzard from overriding our alpha (hooksecurefunc doesn't recurse)
    hooksecurefunc(cdmFrame, "SetAlpha", function(f, alpha)
        if f._ftForceHidden and alpha > 0 then
            f:SetAlpha(0)
        end
    end)
end

function FT:HideCDMIcon()
    local frames = self:FindAllFreezingCDMFrames()
    if not self.hiddenCDMFrames then self.hiddenCDMFrames = {} end

    for _, cdmFrame in ipairs(frames) do
        InstallHideHooks(cdmFrame)
        cdmFrame._ftForceHidden = true
        cdmFrame._arcHiddenByBar = true
        cdmFrame._arcHiddenByBarCdID = FT.SHATTER_CDM_COOLDOWN_ID
        cdmFrame:SetAlpha(0)
        self.hiddenCDMFrames[cdmFrame] = true
    end
end

function FT:ShowCDMIcon()
    if not self.hiddenCDMFrames then return end

    for f in pairs(self.hiddenCDMFrames) do
        f._ftForceHidden = nil
        f._arcHiddenByBar = nil
        f._arcHiddenByBarCdID = nil
        f:SetAlpha(1)
    end
    self.hiddenCDMFrames = {}
end

-- ============================================================
-- FULL SCAN: Find Freezing debuff — CDM first, aura scan fallback
-- ============================================================

function FT:ClearTrackedState()
    FT.trackedInstanceID = nil
    FT.currentStacks = 0
    -- Don't clear cachedCDMFrame — persists across target changes
    -- Phase 2 D-05: snap base segments to 0 so the next show starts
    -- from a clean baseline (no ghost decay inheriting into new combat).
    -- Guarded because ClearTrackedState can fire before CreateBar
    -- during early init paths.
    if self.SnapBarToZero then
        self:SnapBarToZero()
    end
end

local function TryReadFromCDMFrame(cdmFrame)
    if not cdmFrame then return false end

    local auraInstanceID = cdmFrame.auraInstanceID
    if not HasAuraInstanceID(auraInstanceID) then return false end

    local auraDataUnit = cdmFrame.auraDataUnit or "target"
    if auraDataUnit ~= "target" then
        local targetGUID = UnitGUID("target")
        local frameGUID = UnitGUID(auraDataUnit)
        if targetGUID and frameGUID and targetGUID ~= frameGUID then
            return false
        end
    end
    local ok, auraData = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, auraDataUnit, auraInstanceID)
    if ok and auraData then
        FT.trackedInstanceID = auraInstanceID
        local okS, stacks = pcall(function() return auraData.applications or 0 end)
        if okS then FT.currentStacks = stacks end
        return true
    end
    return false
end

-- Public wrapper so Display.lua can call TryReadFromCDMFrame without
-- needing direct access to the file-local function.
function FT:TryReadCDMFrame(cdmFrame)
    return TryReadFromCDMFrame(cdmFrame)
end

-- Scan auras on any unit token (used for nameplate shortcut).
-- Returns true if a Freezing aura was found and tracking state was set.
-- Does NOT call ClearTrackedState — caller is responsible for state hygiene.
local function ScanUnitForFreezing(unit)
    if not UnitExists(unit) then return false end
    for i = 1, 40 do
        local auraData = C_UnitAuras.GetAuraDataByIndex(unit, i, "HARMFUL")
        if not auraData then break end
        if IsFreezingAura(auraData) and HasAuraInstanceID(auraData.auraInstanceID) then
            local okOwner, isOurs = pcall(function()
                return auraData.sourceUnit == "player"
                    or auraData.sourceUnit == "pet"
                    or auraData.isFromPlayerOrPlayerPet
            end)
            if not okOwner or isOurs then
                FT.trackedInstanceID = auraData.auraInstanceID
                local ok, stacks = pcall(function() return auraData.applications or 0 end)
                if ok then FT.currentStacks = stacks end
                return true
            end
        end
    end
    return false
end

-- Nameplate aura data is populated continuously by the engine as units come
-- into range (unlike "target", which the engine only refreshes after a
-- PLAYER_TARGET_CHANGED → UNIT_AURA roundtrip of 1-3 frames). When we target
-- a mob that already has a nameplate, we can read its Freezing aura instantly.
-- Returns true if found + state set.
function FT:TryReadFromNameplate()
    local targetGUID = UnitGUID("target")
    if not targetGUID then return false end
    -- C_NamePlate.GetNamePlates returns only active nameplates — faster and
    -- avoids the nameplate1..40 iteration + gaps in the unit-token sequence.
    local plates = C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
    if plates then
        for _, plate in ipairs(plates) do
            local unit = plate.namePlateUnitToken
            if unit and UnitGUID(unit) == targetGUID then
                return ScanUnitForFreezing(unit)
            end
        end
    end
    return false
end

function FT:FullScanForFreezing()
    -- ClearTrackedState is called HERE so callers don't need to call it
    -- separately. This is the single clear-then-scan entry point.
    -- Callers: OnTargetChanged, HandleAuraUpdate (full update + catch-all),
    -- PollAura (re-scan + CDM fallback). None should call ClearTrackedState
    -- before calling this function — doing so would double-clear and thrash
    -- SnapBarToZero (arming animSnapNext twice, wasting a SetValue(0) pass).
    self:ClearTrackedState()

    if not UnitExists("target") then return end

    -- PRIMARY: Try cached CDM frame
    if TryReadFromCDMFrame(FT.cachedCDMFrame) then return end

    -- SECONDARY: Re-scan CDM viewers
    FT.cachedCDMFrame = self:FindFreezingCDMFrame()
    if TryReadFromCDMFrame(FT.cachedCDMFrame) then return end

    -- TERTIARY: Scan all harmful auras directly
    for i = 1, 40 do
        local auraData = C_UnitAuras.GetAuraDataByIndex("target", i, "HARMFUL")
        if not auraData then break end

        if IsFreezingAura(auraData) and HasAuraInstanceID(auraData.auraInstanceID) then
            local okOwner, isOurs = pcall(function()
                return auraData.sourceUnit == "player"
                    or auraData.sourceUnit == "pet"
                    or auraData.isFromPlayerOrPlayerPet
            end)

            if not okOwner or isOurs then
                FT.trackedInstanceID = auraData.auraInstanceID
                local ok, stacks = pcall(function() return auraData.applications or 0 end)
                if ok then FT.currentStacks = stacks end
                return
            end
        end
    end
end
