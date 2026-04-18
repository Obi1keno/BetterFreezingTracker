-- ============================================================
-- Bar/Bar.lua — Frame creation, segments, border, ApplySettings
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local CrispTexture = FT.Util.CrispTexture
local PixelSnap = FT.Util.PixelSnap
local LSM = FT.LSM

-- Phase 2: smooth fill animator helpers
local ExpEaseStep = FT.Util.ExpEaseStep

-- Phase 2: smooth fill animation tuning (D-06, D-07)
-- Hard-coded — no user-facing toggle in Phase 2 per CONTEXT.md Claude's Discretion.
local SMOOTH_LAMBDA = 20      -- ease-out decay rate; larger = snappier (~120ms settle)
local SMOOTH_EPSILON = 0.01   -- stacks; convergence threshold (sub-pixel at any width)

-- ============================================================
-- SEGMENT LAYOUT (ArcUI per-stack pattern)
-- ============================================================

-- Compute border thickness snapped to physical pixels
local function GetBorderThickness(frame)
    local scale = frame:GetEffectiveScale()
    if PixelUtil and PixelUtil.GetNearestPixelSize then
        return PixelUtil.GetNearestPixelSize(1, scale, 1)
    end
    return PixelSnap(1, scale)
end

function FT:LayoutSegments()
    if not self.frame then return end
    self.segments = self.segments or {}
    self.thresholdOverlays = self.thresholdOverlays or {}
    local p = self.db.profile
    local texturePath = LSM:Fetch("statusbar", p.barTexture) or "Interface\\Buttons\\WHITE8X8"
    local bt = GetBorderThickness(self.frame)
    local baseLevel = self.frame:GetFrameLevel()
    local numSeg = 1              -- continuous bar: a single fill region
    local maxSt = p.maxStacks or 20
    local step = maxSt / numSeg

    -- Bar state colors (baked into frames at layout time, not per-frame)
    local barStates = p.barStates or FT.BAR_STATE_DEFAULTS
    local baseColor = barStates[1].color
    local thresholdState = barStates[4] or barStates[#barStates]
    local thresholdMin = thresholdState.minStacks
    local thresholdColor = thresholdState.color

    -- Work in integer screen pixels (ArcUI pattern)
    local pmult = (768 / (select(2, GetPhysicalScreenSize()) or 768)) / UIParent:GetEffectiveScale()
    local innerWidth = p.barWidth - 2 * bt
    local totalPixels = math.floor(innerWidth / pmult + 0.5)

    for i = 1, numSeg do
        -- Integer pixel boundaries — divide total pixels evenly (ArcUI pattern)
        local startPixel = math.floor((i - 1) * totalPixels / numSeg)
        local endPixel = math.floor(i * totalPixels / numSeg)
        local gapPx = (numSeg > 1) and FT.SEG_GAP_PX or 0
        local sizePixels = math.max(2, endPixel - startPixel - gapPx)
        local offset = bt + startPixel * pmult
        local barSize = sizePixels * pmult
        local segMin = (i - 1) * step
        local segMax = i * step

        -- ── Base segment (baseColor) ──
        local seg = self.segments[i]
        if not seg then
            seg = CreateFrame("StatusBar", nil, self.frame)
            seg:SetStatusBarTexture(texturePath)
            CrispTexture(seg:GetStatusBarTexture())
            seg:SetMinMaxValues(segMin, segMax)
            seg:SetValue(0)
            self.segments[i] = seg
        else
            seg:SetStatusBarTexture(texturePath)
            CrispTexture(seg:GetStatusBarTexture())
            seg:SetMinMaxValues(segMin, segMax)
        end
        seg:SetStatusBarColor(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        seg:SetFrameLevel(baseLevel + i)
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", self.frame, "TOPLEFT", offset, -bt)
        seg:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", offset, bt)
        seg:SetWidth(barSize)

        -- ── Threshold overlay (CDFlow pattern) ──
        -- Layered on top of the base segment at higher frame level.
        -- C++ SetValue() handles the secret value comparison natively.
        local overlay = self.thresholdOverlays[i]
        if not overlay then
            overlay = CreateFrame("StatusBar", nil, self.frame)
            overlay:SetStatusBarTexture(texturePath)
            CrispTexture(overlay:GetStatusBarTexture())
            overlay:SetValue(0)
            overlay:EnableMouse(false)
            self.thresholdOverlays[i] = overlay
        else
            overlay:SetStatusBarTexture(texturePath)
            CrispTexture(overlay:GetStatusBarTexture())
        end
        -- Per-segment overlay range: threshold color covers ALL filled
        -- segments once stacks reach thresholdMin.
        -- - Below threshold (segMax < thresholdMin): overlay uses the
        --   threshold cross range (thresholdMin-1, thresholdMin) so it
        --   flips on when stacks reach threshold — the entire bar recolors.
        -- - Boundary segment (segMin < thresholdMin <= segMax): same cross
        --   range — flips at the threshold cross.
        -- - Above threshold (segMin >= thresholdMin): overlay uses the
        --   segment's own (segMin, segMax) range, so it fills when rawStacks
        --   reaches that segment — same C++ SetValue secret-value path.
        if segMin >= thresholdMin then
            overlay:SetMinMaxValues(segMin, segMax)
        else
            overlay:SetMinMaxValues(thresholdMin - 1, thresholdMin)
        end
        overlay:SetStatusBarColor(thresholdColor[1], thresholdColor[2], thresholdColor[3], thresholdColor[4])
        overlay:SetFrameLevel(baseLevel + numSeg + i)  -- above all base segments
        overlay:ClearAllPoints()
        overlay:SetPoint("TOPLEFT", self.frame, "TOPLEFT", offset, -bt)
        overlay:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", offset, bt)
        overlay:SetWidth(barSize)
    end

    -- ── Phase 3 VIS-02 (D-04..D-09): Full-width threshold overlay ──
    -- One StatusBar spanning the entire inner bar width. Renders the
    -- "smooth unsegmented fill at/above threshold" look (D-04) when
    -- p.smoothAboveThreshold is ON. Visibility is flipped by
    -- ApplySettings (Task A); the threshold-cross flip itself is
    -- handled by the C++ SetMinMaxValues(thresholdMin-1, thresholdMin)
    -- range — SAME pattern as per-segment overlays (Phase 1 D-02).
    --
    -- Invariants (VIS-03):
    -- - D-05: color baked here, never per tick.
    -- - D-06: frame level baseLevel + 2*numSeg + 1 covers per-segment
    --   overlays AND the inter-segment gaps. Per-segment overlays sit
    --   at baseLevel + numSeg + i, i in [1, numSeg]; their max level is
    --   baseLevel + 2*numSeg. Still below border (baseLevel + 50) and
    --   text (baseLevel + 51).
    -- - D-08: never animated — NEVER added to the OnUpdate loop at
    --   Bar.lua:282-312 (which iterates self.segments only).
    -- - Lazy-create guarded by `not self.fullWidthOverlay` so
    --   LayoutSegments remains idempotent across numSegments changes.
    local fw = self.fullWidthOverlay
    if not fw then
        fw = CreateFrame("StatusBar", nil, self.frame)
        fw:SetStatusBarTexture(texturePath)
        CrispTexture(fw:GetStatusBarTexture())
        fw:SetValue(0)
        fw:EnableMouse(false)
        fw:Hide()   -- default OFF; ApplySettings flips on if p.smoothAboveThreshold
        self.fullWidthOverlay = fw
    else
        fw:SetStatusBarTexture(texturePath)
        CrispTexture(fw:GetStatusBarTexture())
    end
    fw:SetMinMaxValues(thresholdMin - 1, thresholdMin)
    fw:SetStatusBarColor(thresholdColor[1], thresholdColor[2],
                         thresholdColor[3], thresholdColor[4])
    fw:SetFrameLevel(baseLevel + 2 * numSeg + 1)  -- D-06
    fw:ClearAllPoints()
    fw:SetPoint("TOPLEFT",     self.frame, "TOPLEFT",     bt, -bt)
    fw:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -bt, bt)

    -- ── Phase 2 D-10: Boundary segment index ──
    -- Compute b such that (b-1)*step < thresholdMin <= b*step.
    -- This is the segment whose stack range CONTAINS thresholdMin and which
    -- must snap (not ease) on every threshold cross to prevent the
    -- POLISH-02 base-color leak under the freshly-flipped overlay.
    -- Recomputed every LayoutSegments() call so numSegments / maxStacks /
    -- thresholdMin changes via the options panel automatically refresh it.
    -- Both inputs (thresholdMin from AceDB, step from numSegments/maxStacks)
    -- are clean integers — no secret values touched here.
    local b = math.ceil(thresholdMin / math.max(step, 1))
    if b < 1 then b = 1 end
    if b > numSeg then b = numSeg end
    self.boundarySegmentIndex = b

    -- Phase 2 D-08 case 2: snap-on-show after layout rebuild.
    -- The next UpdateDisplay() will write fresh seg.animTarget values; mark
    -- each segment so its first OnUpdate tick after that snaps to target
    -- instead of easing from 0. Prevents a distracting "fill-up" animation
    -- on /reload, profile switch, or any options-panel layout rebuild.
    -- Seed animCurrent/animTarget to 0 so the OnUpdate idle early-out
    -- (current ~= target) never reads a nil field.
    for i = 1, numSeg do
        local seg = self.segments[i]
        if seg then
            seg.animCurrent = seg.animCurrent or 0
            seg.animTarget = seg.animTarget or 0
            seg.animSnapNext = true
        end
    end
    self.boundaryCrossPending = false

    -- Hide any excess segments/overlays from a previous higher numSegments
    for i = numSeg + 1, #self.segments do
        if self.segments[i] then self.segments[i]:Hide() end
    end
    for i = numSeg + 1, #self.thresholdOverlays do
        if self.thresholdOverlays[i] then self.thresholdOverlays[i]:Hide() end
    end
end

-- ============================================================
-- FRAME CREATION (ArcUI hierarchy: Frame > bg + bar + segments + border + text)
-- ============================================================

function FT:CreateBar()
    if self.frame then return end
    local p = self.db.profile

    -- Main frame (plain Frame — no BackdropTemplate)
    local anchorFrame = _G[p.anchorParent] or UIParent
    local frame = CreateFrame("Frame", "BetterFreezingTrackerFrame", UIParent)
    frame:SetSize(p.barWidth, p.barHeight)
    frame:SetPoint(p.position.point, anchorFrame, p.position.relPoint, p.position.x, p.position.y)
    frame:SetMovable(not p.locked)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f)
        if f:IsMovable() then f:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint()
        p.position.point = point
        p.position.relPoint = relPoint
        p.position.x = x
        p.position.y = y
        f:ClearAllPoints()
        local anchorFrame2 = _G[p.anchorParent] or UIParent
        f:SetPoint(point, anchorFrame2, relPoint, x, y)
    end)

    self.frame = frame

    -- Background texture (single BACKGROUND layer — ArcUI pattern)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(p.colorBG))
    CrispTexture(bg)
    self.bg = bg

    -- Border: 4 separate pixel-snapped ColorTextures (ArcUI pattern)
    -- Frame levels: segments 1-20, overlays 21-40, border 50, text 51
    local baseLevel = frame:GetFrameLevel()
    local borderFrame = CreateFrame("Frame", nil, frame)
    borderFrame:SetAllPoints()
    borderFrame:SetFrameLevel(baseLevel + 50)

    borderFrame.top = borderFrame:CreateTexture(nil, "OVERLAY")
    CrispTexture(borderFrame.top)
    borderFrame.bottom = borderFrame:CreateTexture(nil, "OVERLAY")
    CrispTexture(borderFrame.bottom)
    borderFrame.left = borderFrame:CreateTexture(nil, "OVERLAY")
    CrispTexture(borderFrame.left)
    borderFrame.right = borderFrame:CreateTexture(nil, "OVERLAY")
    CrispTexture(borderFrame.right)

    self.borderFrame = borderFrame
    self:ApplyBorder()

    -- Main StatusBar (hidden — segments + overlays replace it entirely)
    local bt = GetBorderThickness(frame)
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", bt, -bt)
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -bt, bt)
    bar:SetStatusBarTexture(LSM:Fetch("statusbar", p.barTexture) or "Interface\\Buttons\\WHITE8X8")
    CrispTexture(bar:GetStatusBarTexture())
    bar:SetMinMaxValues(0, p.maxStacks or 20)
    bar:SetValue(0)
    bar:SetStatusBarColor(0.3, 0.6, 0.9, 1)  -- fallback, bar is hidden in segment mode
    bar:SetFrameLevel(baseLevel + 1)

    self.bar = bar

    -- Text frame: highest level so stack text renders above segments + overlays + border
    local textFrame = CreateFrame("Frame", nil, frame)
    textFrame:SetAllPoints(frame)
    textFrame:SetFrameLevel(baseLevel + 51)

    local stackText = textFrame:CreateFontString(nil, "OVERLAY")
    stackText:SetFont("Fonts\\FRIZQT__.TTF", p.fontSize, "OUTLINE")
    stackText:SetPoint("CENTER", textFrame, "CENTER", 0, 0)
    stackText:SetText("0")

    self.stackText = stackText

    -- Segment StatusBars + threshold overlays (CDFlow pattern)
    self.segments = {}
    self.thresholdOverlays = {}
    self:LayoutSegments()

    -- ============================================================
    -- Phase 2: smooth fill animator (D-02, D-03, D-06..D-09)
    -- ============================================================
    -- Single OnUpdate on self.frame. Iterates BASE SEGMENTS ONLY —
    -- self.thresholdOverlays is NEVER touched here. Phase 1's
    -- secret-value-aware overlay color path stays bit-for-bit untouched.
    --
    -- D-04: animation runs on CLEAN floats (seg.animCurrent /
    -- seg.animTarget, seeded from displayStacks in UpdateDisplay). The
    -- OnUpdate body never references rawStacks / FT.currentStacks / any
    -- secret value. See Pitfall 3 in 02-RESEARCH.md.
    --
    -- D-03: always-on for the lifetime of the frame. Hidden state is
    -- handled by SetAlpha(0); SetAlpha(0) does NOT block OnUpdate
    -- (Pitfall 1), but the idle early-out (current ~= target comparison
    -- per segment) collapses the cost to ~numSeg comparisons per frame.
    --
    -- D-09 boundary snap: when self.boundaryCrossPending is true (set by
    -- UpdateDisplay() on a threshold cross — Task 3 of this plan), the
    -- segment whose index == self.boundarySegmentIndex snaps current to
    -- target on this tick and clears the flag. All other segments continue
    -- to ease normally.
    --
    -- D-08 case 2 first-show snap: seg.animSnapNext is armed by
    -- LayoutSegments (Task 1 of this plan) so the first OnUpdate after a
    -- layout rebuild snaps rather than easing from 0.
    frame:SetScript("OnUpdate", function(_, elapsed)
        local segs = self.segments
        if not segs then return end
        local numSeg = 1
        local boundaryIdx = self.boundarySegmentIndex
        local crossPending = self.boundaryCrossPending
        for i = 1, numSeg do
            local seg = segs[i]
            if seg then
                local target = seg.animTarget or 0
                local current = seg.animCurrent or 0
                if current ~= target then
                    if seg.animSnapNext or (i == boundaryIdx and crossPending) then
                        current = target
                        seg.animSnapNext = false
                        if i == boundaryIdx and crossPending then
                            self.boundaryCrossPending = false
                            crossPending = false
                        end
                    else
                        current = ExpEaseStep(current, target, SMOOTH_LAMBDA, elapsed)
                        if math.abs(target - current) <= SMOOTH_EPSILON then
                            current = target
                        end
                    end
                    seg.animCurrent = current
                    seg:SetValue(current)
                end
            end
        end
    end)

    -- Apply persisted toggle states (hideStackText, smoothAboveThreshold)
    -- so saved values take effect on /reload without waiting for a user click.
    self:ApplySettings()
end

-- Apply/update the 4-texture border (ArcUI pattern)
function FT:ApplyBorder()
    if not self.frame or not self.borderFrame then return end
    local p = self.db.profile
    local bt = GetBorderThickness(self.frame)
    local br, bg, bb, ba = unpack(p.colorBorder)
    local bf = self.borderFrame

    bf.top:ClearAllPoints()
    bf.top:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
    bf.top:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, 0)
    bf.top:SetHeight(bt)
    bf.top:SetColorTexture(br, bg, bb, ba)

    bf.bottom:ClearAllPoints()
    bf.bottom:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, 0)
    bf.bottom:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, 0)
    bf.bottom:SetHeight(bt)
    bf.bottom:SetColorTexture(br, bg, bb, ba)

    bf.left:ClearAllPoints()
    bf.left:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -bt)
    bf.left:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, bt)
    bf.left:SetWidth(bt)
    bf.left:SetColorTexture(br, bg, bb, ba)

    bf.right:ClearAllPoints()
    bf.right:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, -bt)
    bf.right:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", 0, bt)
    bf.right:SetWidth(bt)
    bf.right:SetColorTexture(br, bg, bb, ba)
end

-- ============================================================
-- APPLY SETTINGS: Rebuild visuals from current DB profile
-- ============================================================

function FT:ApplySettings()
    if not self.frame then return end
    local p = self.db.profile

    self.frame:SetSize(p.barWidth, p.barHeight)
    self.frame:SetMovable(not p.locked)

    -- Re-anchor to configured parent
    local anchorFrame = _G[p.anchorParent] or UIParent
    self.frame:ClearAllPoints()
    self.frame:SetPoint(p.position.point, anchorFrame, p.position.relPoint, p.position.x, p.position.y)

    -- Background
    self.bg:SetColorTexture(unpack(p.colorBG))

    -- Border
    self:ApplyBorder()

    -- Main StatusBar
    local bt = GetBorderThickness(self.frame)
    self.bar:ClearAllPoints()
    self.bar:SetPoint("TOPLEFT", self.frame, "TOPLEFT", bt, -bt)
    self.bar:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -bt, bt)
    self.bar:SetStatusBarTexture(LSM:Fetch("statusbar", p.barTexture) or "Interface\\Buttons\\WHITE8X8")
    CrispTexture(self.bar:GetStatusBarTexture())
    self.bar:SetMinMaxValues(0, p.maxStacks or 20)

    -- Text
    self.stackText:SetFont("Fonts\\FRIZQT__.TTF", p.fontSize, "OUTLINE")

    -- Recalculate segment boundaries
    self:LayoutSegments()

    -- Phase 3 VIS-01 (D-01..D-03): stack text visibility consumer.
    -- Hide/Show is not a protected API — safe in combat. Per D-02 we NEVER
    -- destroy/recreate self.stackText; only its shown-state flips.
    if self.stackText then
        if p.hideStackText then
            self.stackText:Hide()
        else
            self.stackText:Show()
        end
    end

    -- Phase 3 VIS-02 (D-07): full-width overlay visibility consumer.
    -- LayoutSegments above already lazy-created the frame and baked
    -- color/range/frame-level. This block flips its Show/Hide state
    -- based on the toggle. When OFF the overlay hides entirely (saves
    -- the C++ SetValue work per tick per Pitfall 2). When ON, the C++
    -- SetMinMaxValues(thresholdMin-1, thresholdMin) range handles the
    -- "flip visible at threshold cross" logic natively — NEVER wrap
    -- this in a Lua rawStacks comparison (Phase 1 secret-value rule).
    if self.fullWidthOverlay then
        if p.smoothAboveThreshold then
            self.fullWidthOverlay:Show()
        else
            self.fullWidthOverlay:Hide()
        end
    end

    self:UpdateDisplay()
end

-- ============================================================
-- PHASE 2 D-05: Snap base segments to zero
-- ============================================================

-- Called from ClearTrackedState() (Core/Scanner.lua) and any sibling
-- reset path that drops the bar to alpha 0. Forces every base segment's
-- animation state to 0 so the next show starts from a clean baseline —
-- no "ghost decay" of a previously partially-filled bar inheriting into
-- a new combat.
--
-- INVARIANT (plan 02-04 fix for UAT bug 2026-04-08): post-clear state
-- is "snap on next show" — consistent with LayoutSegments' D-08 case 2
-- arming at Bar.lua:146. Both sites must agree or first-show after any
-- clear will visibly fill from 0 (POLISH-01 first-show, D-05 target
-- switch, D-08 case 2 reload all failed because this function used to
-- set animSnapNext = false, wiping the LayoutSegments arm on every
-- FullScanForFreezing → ClearTrackedState → SnapBarToZero path).
--
-- The ONLY legitimate site that clears animSnapNext to false is the
-- OnUpdate consumer (Bar.lua:291), which clears the flag AFTER
-- performing the snap. No reset / clear / hide path should ever write
-- animSnapNext = false.
--
-- Overlays are NOT touched here — they're driven by rawStacks via
-- SetValue in UpdateDisplay() and follow the secret-value path
-- independently. Touching overlays here would violate D-01.
function FT:SnapBarToZero()
    local segs = self.segments
    if not segs then return end
    for i = 1, #segs do
        local seg = segs[i]
        if seg then
            seg.animCurrent = 0
            seg.animTarget = 0
            seg.animSnapNext = true
            seg:SetValue(0)
        end
    end
    self.boundaryCrossPending = false
end
