-- ============================================================
-- Core/Init.lua — Addon creation, constants, defaults, lifecycle
-- Addon creation, constants, defaults, and lifecycle
-- ============================================================

local FT = LibStub("AceAddon-3.0"):NewAddon("BetterFreezingTracker",
    "AceEvent-3.0", "AceTimer-3.0", "AceConsole-3.0")

local LSM = LibStub("LibSharedMedia-3.0")
local LCG = LibStub("LibCustomGlow-1.0", true)
local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")

-- Expose libs so other files can access them via FT namespace
FT.LSM = LSM
FT.LCG = LCG
FT.AceConfig = AceConfig
FT.AceConfigDialog = AceConfigDialog

-- ============================================================
-- SPELL CONSTANTS
-- ============================================================

FT.FREEZING_SPELL_NAME = "Freezing"
FT.FREEZING_SPELL_ID = 1221389
FT.SHATTER_SPELL_ID = 1246769
FT.SHATTER_CDM_COOLDOWN_ID = 93744

-- ============================================================
-- CDM VIEWER NAMES (Blizzard's Cooldown Manager frames)
-- ============================================================

FT.CDM_VIEWER_NAMES = {
    "BuffIconCooldownViewer",
    "BuffBarCooldownViewer",
    "CooldownIconCooldownViewer",
    "CooldownBarCooldownViewer",
}

-- ============================================================
-- BAR STATES: ordered thresholds that drive color + glow
-- ============================================================

FT.BAR_STATE_DEFAULTS = {
    { minStacks = 0,  color = { 1.00, 0.20, 0.20, 1.0 }, glow = false, glowColor = { 1.00, 0.20, 0.20, 1.0 } },  -- 0-5 (red)
    { minStacks = 5,  color = { 1.00, 0.90, 0.20, 1.0 }, glow = false, glowColor = { 1.00, 0.90, 0.20, 1.0 } },  -- 5-10 (yellow)
    { minStacks = 10, color = { 0.10, 1.00, 0.40, 1.0 }, glow = false, glowColor = { 0.10, 1.00, 0.40, 1.0 } },  -- 10-15 (green)
    { minStacks = 15, color = { 0.20, 0.55, 1.00, 1.0 }, glow = true,  glowColor = { 0.20, 0.55, 1.00, 1.0 } },  -- 15-20 (blue)
}

-- ============================================================
-- ACEDB DEFAULTS
-- ============================================================

FT.dbDefaults = {
    profile = {
        barWidth = 280,
        barHeight = 22,
        fontSize = 14,
        numSegments = 20,
        colorBG     = { 0.08, 0.08, 0.12, 0.85 },
        colorBorder = { 0.25, 0.25, 0.30, 1.0 },
        maxStacks = 20,
        barTexture = "Blizzard",
        locked = false,
        hideStackText = false,          -- Phase 3 VIS-01 D-01: hide numeric stack text
        smoothAboveThreshold = false,   -- Phase 3 VIS-02 D-10: full-width overlay render
        anchorParent = "UIParent",
        position = {
            point = "CENTER",
            relPoint = "CENTER",
            x = 0,
            y = -200,
        },
        barStates = nil,  -- initialized in OnInitialize
    },
}

-- ============================================================
-- TRACKING STATE (shared via FT namespace)
-- ============================================================

FT.trackedInstanceID = nil   -- auraInstanceID of the Freezing debuff
FT.currentStacks = 0         -- cached stack count (may be secret in combat)
FT.cachedCDMFrame = nil      -- cached CDM frame reference
FT.lastResolvedStateIndex = 0

-- ============================================================
-- SEGMENT CONSTANTS
-- ============================================================

FT.SEG_GAP_PX = 1

-- ============================================================
-- SMOOTH INTERPOLATION
-- ============================================================

FT.SMOOTH_INTERPOLATION = Enum and Enum.StatusBarInterpolation
    and Enum.StatusBarInterpolation.ExponentialEaseOut or nil

-- ============================================================
-- ACEADDON LIFECYCLE
-- ============================================================

function FT:OnInitialize()
    self.db = LibStub("AceDB-3.0"):New("BetterFreezingTrackerDB", self.dbDefaults, true)

    local bs = self.db.profile.barStates
    if not bs or type(bs) ~= "table" or #bs < 4 then
        self.db.profile.barStates = self.Util.DeepCopyBarStates(self.BAR_STATE_DEFAULTS)
    end

    self.AceConfig:RegisterOptionsTable("BetterFreezingTracker", self:GetOptionsTable())
    self.AceConfigDialog:AddToBlizOptions("BetterFreezingTracker", "BetterFreezingTracker")
    self:RegisterChatCommand("ft", "HandleSlashCommand")
end

function FT:OnEnable()
    self:CreateBar()

    -- Deferred re-layout: UIParent:GetEffectiveScale() may not have settled
    -- when CreateBar runs during OnEnable. Pixel boundaries computed against
    -- a transient scale produce overlapping segments. Re-running LayoutSegments
    -- one frame later (C_Timer.After(0)) ensures the final UI scale is used.
    -- This fixes the "segment overlap on /reload" bug that was only fixable
    -- by nudging the segment slider.
    C_Timer.After(0, function()
        if self.frame then
            self:LayoutSegments()
            self:UpdateDisplay()
        end
    end)

    self:RegisterEvent("UNIT_AURA", "HandleAuraUpdate")
    self:RegisterEvent("PLAYER_TARGET_CHANGED", "OnTargetChanged")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnTargetChanged")

    self:FullScanForFreezing()
    self:UpdateDisplay()

    self._startupRetries = 0
    self._startupTimer = self:ScheduleRepeatingTimer("StartupHideScan", 0.5)

    print("|cff00ccff[BetterFreezingTracker]|r loaded — type /ft to open options.")
end

function FT:StartupHideScan()
    self._startupRetries = (self._startupRetries or 0) + 1
    local frames = self:FindAllFreezingCDMFrames() or {}

    if #frames > 0 then
        self:HideCDMIcon()
        self:CancelTimer(self._startupTimer)
        self._startupTimer = nil
        return
    end

    if self._startupRetries >= 20 then
        self:CancelTimer(self._startupTimer)
        self._startupTimer = nil
    end
end

function FT:OnDisable()
    self:StopTicker()
    if self._startupTimer then
        self:CancelTimer(self._startupTimer)
        self._startupTimer = nil
    end
    self:ShowCDMIcon()
    self:UnregisterAllEvents()
end
