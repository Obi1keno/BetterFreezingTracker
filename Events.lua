-- ============================================================
-- Events.lua — UNIT_AURA handler, target change
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local HasAuraInstanceID = FT.Util.HasAuraInstanceID
local IsFreezingAura = FT.Util.IsFreezingAura

-- ============================================================
-- EVENT HANDLERS (AceEvent)
-- ============================================================

function FT:HandleAuraUpdate(_, unit, updateInfo)
    if unit ~= "target" then return end

    if not UnitExists("target") then
        self:ClearTrackedState()
        self:UpdateDisplay()
        return
    end

    if not updateInfo or updateInfo.isFullUpdate then
        self:FullScanForFreezing()
        self:UpdateDisplay()
        return
    end

    -- Process removals first (ArcUI pattern)
    if type(updateInfo.removedAuraInstanceIDs) == "table" and HasAuraInstanceID(FT.trackedInstanceID) then
        for _, instanceID in ipairs(updateInfo.removedAuraInstanceIDs) do
            local ok, match = pcall(function() return instanceID == FT.trackedInstanceID end)
            if ok and match then
                self:ClearTrackedState()
                break
            end
        end
    end

    -- Process additions
    if type(updateInfo.addedAuras) == "table" then
        for _, auraData in ipairs(updateInfo.addedAuras) do
            if IsFreezingAura(auraData) and HasAuraInstanceID(auraData.auraInstanceID) then
                local okOwner, isOurs = pcall(function()
                    return auraData.sourceUnit == "player"
                        or auraData.sourceUnit == "pet"
                        or auraData.isFromPlayerOrPlayerPet
                end)
                if not okOwner or isOurs then
                    FT.trackedInstanceID = auraData.auraInstanceID
                    local okS, stacks = pcall(function() return auraData.applications or 0 end)
                    if okS then FT.currentStacks = stacks end
                end
            end
        end
    end

    -- Process updates (O(1) via tracked instance ID)
    if type(updateInfo.updatedAuraInstanceIDs) == "table" and HasAuraInstanceID(FT.trackedInstanceID) then
        for _, instanceID in ipairs(updateInfo.updatedAuraInstanceIDs) do
            local ok, match = pcall(function() return instanceID == FT.trackedInstanceID end)
            if ok and match then
                local ok2, auraData = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "target", instanceID)
                if ok2 and auraData then
                    local okS, stacks = pcall(function() return auraData.applications or 0 end)
                    if okS then FT.currentStacks = stacks end
                else
                    -- FullScanForFreezing calls ClearTrackedState at its top.
                    self:FullScanForFreezing()
                end
                break
            end
        end
    end

    -- Catch-all rescan
    if not HasAuraInstanceID(FT.trackedInstanceID) then
        self:FullScanForFreezing()
    end

    self:UpdateDisplay()
end

function FT:OnTargetChanged()
    FT.cachedCDMFrame = nil

    -- FullScanForFreezing calls ClearTrackedState at its top (Scanner.lua:167),
    -- which zeros trackedInstanceID/currentStacks and calls SnapBarToZero.
    -- Calling ClearTrackedState here first would double-clear, thrashing
    -- animation state (two SnapBarToZero calls) for no benefit.
    self:FullScanForFreezing()

    -- INSTANT PATH: If the target scan came back empty but the target has a
    -- visible nameplate, read the aura from the nameplate unit. The engine
    -- populates nameplate aura data continuously (not just on target change),
    -- so it's already cached and available in the same frame — unlike the
    -- "target" token which lags 1-3 frames after PLAYER_TARGET_CHANGED.
    if not HasAuraInstanceID(FT.trackedInstanceID) and UnitExists("target") then
        self:TryReadFromNameplate()
    end

    self:UpdateDisplay()

    -- WoW defers aura data by 1-3 frames after a target switch. If the scan
    -- found nothing but a valid alive target exists, schedule a sequence of
    -- retry scans on the next few frames (~16ms each). Each retry bails out
    -- immediately if the aura has already been picked up (by an earlier retry
    -- or by a UNIT_AURA event). This makes target-switch display feel instant
    -- instead of waiting for the next PollAura tick (50ms).
    if not HasAuraInstanceID(FT.trackedInstanceID)
       and UnitExists("target") and not UnitIsDead("target") then
        local function retryScan()
            if UnitExists("target") and not HasAuraInstanceID(FT.trackedInstanceID) then
                self:FullScanForFreezing()
                self:UpdateDisplay()
            end
        end
        C_Timer.After(0, retryScan)
        C_Timer.After(0.016, retryScan)
        C_Timer.After(0.033, retryScan)
    end
end
