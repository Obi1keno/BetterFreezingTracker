-- ============================================================
-- Bar/Display.lua — UpdateDisplay, polling ticker
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local HasAuraInstanceID = FT.Util.HasAuraInstanceID

local function LerpColor(c1, c2, t)
    return
        c1[1] + (c2[1] - c1[1]) * t,
        c1[2] + (c2[2] - c1[2]) * t,
        c1[3] + (c2[3] - c1[3]) * t,
        c1[4] + (c2[4] - c1[4]) * t
end

local function GetGradientColor(barStates, stacks)
    if not barStates or #barStates == 0 then
        return 1, 1, 1, 1
    end
    if #barStates == 1 then
        local c = barStates[1].color
        return c[1], c[2], c[3], c[4]
    end

    local s = math.max(0, stacks or 0)
    for i = 1, #barStates - 1 do
        local a = barStates[i]
        local b = barStates[i + 1]
        local amin = a.minStacks or 0
        local bmin = b.minStacks or amin + 1
        if s <= bmin then
            local span = math.max(1, bmin - amin)
            local t = math.max(0, math.min(1, (s - amin) / span))
            return LerpColor(a.color, b.color, t)
        end
    end

    local c = barStates[#barStates].color
    return c[1], c[2], c[3], c[4]
end

-- ============================================================
-- UPDATE DISPLAY: Refreshes bar visuals from cached state
-- ============================================================

function FT:UpdateDisplay()
    if not self.frame then return end
    local p = self.db.profile
    local barStates = p.barStates or FT.BAR_STATE_DEFAULTS

    -- Tracking state: CDM frame presence OR trackedInstanceID (OOC fallback)
    local isTracking = (FT.cachedCDMFrame ~= nil and FT.trackedInstanceID ~= nil)
        or HasAuraInstanceID(FT.trackedInstanceID)

    -- ── Secret value detection (CDFlow pattern: short-circuit safe) ──
    local rawStacks = FT.currentStacks
    local isSecret = issecretvalue and issecretvalue(rawStacks)

    -- ── Arc detector: decode secret value for glow + text only ──
    -- Color thresholds are handled by overlays in C++, not Lua comparisons.
    local displayStacks
    if isSecret then
        FT.ArcDetector.Feed(rawStacks, p.maxStacks, self.frame)
        displayStacks = FT.ArcDetector.GetExactCount(p.maxStacks)
    else
        displayStacks = rawStacks or 0
    end

    -- ── Visibility ──
    local hasStacks
    if isSecret then
        hasStacks = isTracking  -- can't compare secret > 0, assume stacks exist
    else
        hasStacks = isTracking and (displayStacks > 0)
    end

    -- ── Text: SetText accepts secret values natively in C++ ──
    if isTracking then
        self.stackText:SetText(isSecret and rawStacks or tostring(displayStacks))
    else
        self.stackText:SetText("")
    end

    -- ── Segments + threshold overlays: feed rawStacks to all ──
    -- C++ SetValue() handles secret values natively. Colors are baked
    -- into the frames at layout time (LayoutSegments). No Lua comparison
    -- needed — overlays become visible when stacks reach the threshold.
    self.bar:SetAlpha(1)
    -- Phase 2 D-11: read thresholdMin ONCE, from the CLEAN AceDB integer.
    -- Used below for cross detection against the CLEAN displayStacks target.
    -- Both sides of the cross comparison are clean — NEVER compare rawStacks
    -- (secret value in combat). See 02-RESEARCH.md Pitfall 3.
    local thresholdMin = (barStates[4] and barStates[4].minStacks)
        or (barStates[2] and barStates[2].minStacks)
        or 10
    local numSeg = 1
    for i = 1, numSeg do
        local seg = self.segments[i]
        if seg then
            if isSecret then
                -- ── Combat path: feed rawStacks directly to C++ SetValue. ──
                -- Each segment's [segMin, segMax] range (set in LayoutSegments)
                -- produces correct proportional fill via the StatusBar's native
                -- secret-value-aware C++ code — same pattern used for overlays.
                -- Animation is bypassed in combat (OnUpdate idles because we
                -- keep animCurrent == animTarget). animSnapNext is armed so the
                -- combat → OOC transition snaps rather than easing from a stale
                -- value.
                seg:SetValue(rawStacks)
                seg.animCurrent = seg.animTarget  -- keep OnUpdate idle
                seg.animSnapNext = true           -- snap on combat→OOC transition
            else
                -- ── OOC path: write CLEAN target for the Phase 2 animator. ──
                -- The OnUpdate handler reads seg.animTarget and steps
                -- seg.animCurrent toward it via ExpEaseStep.
                local prevTarget = seg.animTarget or 0
                local newTarget = displayStacks
                -- D-11: cross detection uses CLEAN integers only.
                if (prevTarget < thresholdMin) ~= (newTarget < thresholdMin) then
                    self.boundaryCrossPending = true
                end
                seg.animTarget = newTarget
            end
            seg:Show()
        end
        -- ── Threshold overlay: UNCHANGED from Phase 1. ──
        -- Overlays run on rawStacks directly — this is the ONLY place the
        -- secret-value-aware C++ color path lives. Do NOT wrap this in any
        -- Lua comparison or interpolation. Do NOT animate overlays. D-01.
        local overlay = self.thresholdOverlays[i]
        if overlay then overlay:Hide() end
    end

    -- Continuous bar rendering.
    self.bar:SetValue(rawStacks)
    local r, g, b, a = GetGradientColor(barStates, displayStacks)
    self.bar:SetStatusBarColor(r, g, b, a)
    local resolvedState, resolvedIdx = FT.Util.ResolveBarState(barStates, displayStacks)
    if resolvedIdx ~= FT.lastResolvedStateIndex then
        FT.Util.ApplyGlow(self.frame, resolvedState, resolvedIdx)
        FT.lastResolvedStateIndex = resolvedIdx
    end

    if self.fullWidthOverlay then
        self.fullWidthOverlay:Hide()
    end

    for i = numSeg + 1, #self.segments do
        if self.segments[i] then self.segments[i]:Hide() end
    end
    for i = numSeg + 1, #self.thresholdOverlays do
        if self.thresholdOverlays[i] then self.thresholdOverlays[i]:Hide() end
    end

    -- ── Frame visibility ──
    self:HideCDMIcon()
    if hasStacks then
        self.frame:SetAlpha(1.0)
    elseif UnitExists("target") and not UnitIsDead("target") then
        self.frame:SetAlpha(0.3)
    else
        self.frame:SetAlpha(0)
    end

    -- ── Ticker management ──
    if (isTracking or (UnitExists("target") and not UnitIsDead("target"))) and not self.tickerHandle then
        self:StartTicker()
    elseif (not UnitExists("target") or (not isTracking and UnitIsDead("target"))) and self.tickerHandle then
        self:StopTicker()
    end
end

-- ============================================================
-- POLLING TICKER (AceTimer replaces C_Timer)
-- ============================================================

function FT:StartTicker()
    if self.tickerHandle then return end
    self.tickerHandle = self:ScheduleRepeatingTimer("PollAura", 0.05)
end

function FT:StopTicker()
    if self.tickerHandle then
        self:CancelTimer(self.tickerHandle)
        self.tickerHandle = nil
    end
end

function FT:PollAura()
    if not UnitExists("target") then
        self:StopTicker()
        self:ClearTrackedState()
        self:UpdateDisplay()
        return
    end

    if not HasAuraInstanceID(FT.trackedInstanceID) then
        -- trackedInstanceID is nil (post-target-switch) or stale.
        -- Re-scan instead of giving up — the aura data for the new target
        -- may not have been ready when OnTargetChanged fired.
        self:FullScanForFreezing()
        self:UpdateDisplay()
        if not HasAuraInstanceID(FT.trackedInstanceID) then
            -- Re-scan found nothing. Only stop polling if the target is
            -- gone or dead — a live target may have aura data arriving
            -- on the next frame (WoW defers aura data after target switch).
            -- Keeping the ticker alive lets the next poll tick pick it up
            -- instead of waiting for a UNIT_AURA event that may not fire.
            if not UnitExists("target") or UnitIsDead("target") then
                self:StopTicker()
            end
        end
        return
    end

    local ok, auraData = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "target", FT.trackedInstanceID)
    if ok and auraData then
        local okS, newStacks = pcall(function() return auraData.applications or 0 end)
        if not okS then newStacks = FT.currentStacks end
        local okC, changed = pcall(function() return newStacks ~= FT.currentStacks end)
        if (okC and changed) or not okC then
            FT.currentStacks = newStacks
            self:UpdateDisplay()
        end
    else
        -- Aura gone or tainted — try CDM re-discovery, then clear
        FT.cachedCDMFrame = self:FindFreezingCDMFrame()
        if self:TryReadCDMFrame(FT.cachedCDMFrame) then
            self:UpdateDisplay()
        else
            -- FullScanForFreezing calls ClearTrackedState at its top —
            -- no need to call it separately here.
            self:FullScanForFreezing()
            self:UpdateDisplay()
        end
    end
end
