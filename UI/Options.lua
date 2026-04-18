-- ============================================================
-- UI/Options.lua — AceConfig options table, slash commands
-- Options panel and slash command handler
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local LSM = FT.LSM
local AceConfigDialog = FT.AceConfigDialog

-- ============================================================
-- ACECONFIG OPTIONS TABLE
-- ============================================================

function FT:GetOptionsTable()
    local opts = {
        name = "BetterFreezingTracker",
        type = "group",
        args = {
            -- ── Bar Settings ──────────────────────────────────────
            barHeader = {
                order = 1,
                type = "header",
                name = "Bar Settings",
            },
            barWidth = {
                order = 2,
                type = "range",
                name = "Width",
                min = 100, max = 600, step = 1,
                get = function() return self.db.profile.barWidth end,
                set = function(_, v) self.db.profile.barWidth = v; self:ApplySettings() end,
            },
            barHeight = {
                order = 3,
                type = "range",
                name = "Height",
                min = 10, max = 60, step = 1,
                get = function() return self.db.profile.barHeight end,
                set = function(_, v) self.db.profile.barHeight = v; self:ApplySettings() end,
            },
            barTexture = {
                order = 4,
                type = "select",
                name = "Bar Texture",
                dialogControl = "LSM30_Statusbar",
                values = LSM:HashTable("statusbar"),
                get = function() return self.db.profile.barTexture end,
                set = function(_, v) self.db.profile.barTexture = v; self:ApplySettings() end,
            },
            fontSize = {
                order = 5,
                type = "range",
                name = "Font Size",
                min = 8, max = 24, step = 1,
                get = function() return self.db.profile.fontSize end,
                set = function(_, v) self.db.profile.fontSize = v; self:ApplySettings() end,
            },
            numSegments = {
                order = 6,
                type = "range",
                name = "Segments",
                desc = "Number of segments across the bar (1 = continuous, 20 = one per stack)",
                min = 1, max = 20, step = 1,
                get = function() return self.db.profile.numSegments end,
                set = function(_, v) self.db.profile.numSegments = v; self:ApplySettings() end,
            },
            locked = {
                order = 7,
                type = "toggle",
                name = "Lock Position",
                get = function() return self.db.profile.locked end,
                set = function(_, v) self.db.profile.locked = v; self:ApplySettings() end,
            },
            hideStackText = {
                order = 8,
                type = "toggle",
                name = "Hide stack counter",
                desc = "Hide the numeric stack text on the bar.",
                get = function() return self.db.profile.hideStackText end,
                set = function(_, v) self.db.profile.hideStackText = v; self:ApplySettings() end,
            },
            smoothAboveThreshold = {
                order = 9,
                type = "toggle",
                name = "Smooth bar at/above threshold",
                desc = "Render the bar as a continuous unsegmented fill when stacks reach the threshold.",
                get = function() return self.db.profile.smoothAboveThreshold end,
                set = function(_, v) self.db.profile.smoothAboveThreshold = v; self:ApplySettings() end,
            },

            -- ── Bar Colors ────────────────────────────────────────
            colorsHeader = {
                order = 20,
                type = "header",
                name = "Bar Colors",
            },
            colorBG = {
                order = 21,
                type = "color",
                name = "Background",
                hasAlpha = true,
                get = function()
                    local c = self.db.profile.colorBG or { 0.08, 0.08, 0.12, 0.85 }
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.colorBG = { r, g, b, a }
                    self:ApplySettings()
                end,
            },
            colorBorder = {
                order = 22,
                type = "color",
                name = "Border",
                hasAlpha = true,
                get = function()
                    local c = self.db.profile.colorBorder or { 0.25, 0.25, 0.30, 1.0 }
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.colorBorder = { r, g, b, a }
                    self:ApplySettings()
                end,
            },

            -- ── Base State ────────────────────────────────────────
            baseHeader = {
                order = 30,
                type = "header",
                name = "Stack Color Gradient",
            },
            baseColor = {
                order = 31,
                type = "color",
                name = "0-5 Color",
                desc = "Bar color for low stacks.",
                hasAlpha = true,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[1] or FT.BAR_STATE_DEFAULTS[1]
                    local c = s.color
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.barStates[1].color = { r, g, b, a }
                    self.db.profile.barStates[1].glowColor = { r, g, b, a }
                    self:ApplySettings()
                end,
            },
            baseGlow = {
                order = 32,
                type = "toggle",
                name = "0-5 Glow Effect",
                desc = "Show pixel glow around bar in 0-5 state",
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[1] or FT.BAR_STATE_DEFAULTS[1]
                    return s.glow
                end,
                set = function(_, v)
                    self.db.profile.barStates[1].glow = v
                    FT.lastResolvedStateIndex = 0
                    self:UpdateDisplay()
                end,
            },

            midColor = {
                order = 33,
                type = "color",
                name = "5-10 Color",
                desc = "Bar color for mid-low stacks.",
                hasAlpha = true,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[2] or FT.BAR_STATE_DEFAULTS[2]
                    local c = s.color
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.barStates[2].color = { r, g, b, a }
                    self.db.profile.barStates[2].glowColor = { r, g, b, a }
                    self:ApplySettings()
                end,
            },

            -- ── 10+ State ───────────────────────────────────
            thresholdHeader = {
                order = 40,
                type = "header",
                name = "10+ Colors",
            },
            thresholdMin = {
                order = 41,
                type = "range",
                name = "10-15 Start (stacks)",
                desc = "Stack count at which the bar switches to 10-15 color.",
                min = 1, max = 19, step = 1,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[3] or FT.BAR_STATE_DEFAULTS[3]
                    return s.minStacks
                end,
                set = function(_, v)
                    self.db.profile.barStates[3].minStacks = v
                    if self.db.profile.barStates[4].minStacks < v + 1 then
                        self.db.profile.barStates[4].minStacks = v + 1
                    end
                    self:ApplySettings()
                end,
            },
            thresholdColor = {
                order = 42,
                type = "color",
                name = "10-15 Color",
                desc = "Bar color for 10-15 stacks.",
                hasAlpha = true,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[3] or FT.BAR_STATE_DEFAULTS[3]
                    local c = s.color
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.barStates[3].color = { r, g, b, a }
                    self.db.profile.barStates[3].glowColor = { r, g, b, a }
                    self:ApplySettings()
                end,
            },
            thresholdGlow = {
                order = 43,
                type = "toggle",
                name = "10-15 Glow Effect",
                desc = "Show pixel glow around bar in 10-15 state.",
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[3] or FT.BAR_STATE_DEFAULTS[3]
                    return s.glow
                end,
                set = function(_, v)
                    self.db.profile.barStates[3].glow = v
                    FT.lastResolvedStateIndex = 0
                    self:UpdateDisplay()
                end,
            },
            highMin = {
                order = 44,
                type = "range",
                name = "15-20 Start (stacks)",
                desc = "Stack count at which the bar switches to 15-20 color.",
                min = 2, max = 20, step = 1,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[4] or FT.BAR_STATE_DEFAULTS[4]
                    return s.minStacks
                end,
                set = function(_, v)
                    local low = self.db.profile.barStates[3].minStacks or 10
                    self.db.profile.barStates[4].minStacks = math.max(v, low + 1)
                    self:ApplySettings()
                end,
            },
            highColor = {
                order = 45,
                type = "color",
                name = "15-20 Color",
                desc = "Bar color for 15-20 stacks.",
                hasAlpha = true,
                get = function()
                    local s = self.db.profile.barStates and self.db.profile.barStates[4] or FT.BAR_STATE_DEFAULTS[4]
                    local c = s.color
                    return c[1], c[2], c[3], c[4]
                end,
                set = function(_, r, g, b, a)
                    self.db.profile.barStates[4].color = { r, g, b, a }
                    self.db.profile.barStates[4].glowColor = { r, g, b, a }
                    self:ApplySettings()
                end,
            },

            -- ── CDM Integration ───────────────────────────────────
            cdmHeader = {
                order = 50,
                type = "header",
                name = "CDM Integration",
            },
            anchorParent = {
                order = 52,
                type = "select",
                name = "Anchor Parent Frame",
                desc = "Frame to anchor to.",
                values = {
                    ["UIParent"]              = "Blizzard: UIParent",
                    ["EssentialCooldownViewer"] = "Blizzard: Essential Cooldown Viewer",
                    ["BCDM_PowerBar"]         = "BCDM: Power Bar",
                    ["BCDM_SecondaryPowerBar"] = "BCDM: Secondary Power Bar",
                    ["UUF_Player"]            = "UnhaltedUnitFrames: Player Frame",
                    ["UUF_Target"]            = "UnhaltedUnitFrames: Target Frame",
                    ["UUF_Pet"]               = "UnhaltedUnitFrames: Pet Frame",
                },
                sorting = {
                    "UIParent",
                    "EssentialCooldownViewer",
                    "BCDM_PowerBar",
                    "BCDM_SecondaryPowerBar",
                    "UUF_Player",
                    "UUF_Target",
                    "UUF_Pet",
                },
                get = function() return self.db.profile.anchorParent end,
                set = function(_, v)
                    self.db.profile.anchorParent = v
                    self:ApplySettings()
                end,
            },
            sourcePoint = {
                order = 53,
                type = "select",
                name = "Source Point",
                desc = "The anchor point on this bar",
                values = {
                    CENTER = "CENTER", TOP = "TOP", BOTTOM = "BOTTOM",
                    LEFT = "LEFT", RIGHT = "RIGHT",
                    TOPLEFT = "TOPLEFT", TOPRIGHT = "TOPRIGHT",
                    BOTTOMLEFT = "BOTTOMLEFT", BOTTOMRIGHT = "BOTTOMRIGHT",
                },
                get = function() return self.db.profile.position.point end,
                set = function(_, v)
                    self.db.profile.position.point = v
                    self:ApplySettings()
                end,
            },
            relPoint = {
                order = 54,
                type = "select",
                name = "Relative Point",
                desc = "The anchor point on the parent frame",
                values = {
                    CENTER = "CENTER", TOP = "TOP", BOTTOM = "BOTTOM",
                    LEFT = "LEFT", RIGHT = "RIGHT",
                    TOPLEFT = "TOPLEFT", TOPRIGHT = "TOPRIGHT",
                    BOTTOMLEFT = "BOTTOMLEFT", BOTTOMRIGHT = "BOTTOMRIGHT",
                },
                get = function() return self.db.profile.position.relPoint end,
                set = function(_, v)
                    self.db.profile.position.relPoint = v
                    self:ApplySettings()
                end,
            },
            xOffset = {
                order = 55,
                type = "range",
                name = "X Offset",
                min = -1000, max = 1000, step = 1,
                get = function() return self.db.profile.position.x end,
                set = function(_, v)
                    self.db.profile.position.x = v
                    self:ApplySettings()
                end,
            },
            yOffset = {
                order = 56,
                type = "range",
                name = "Y Offset",
                min = -1000, max = 1000, step = 1,
                get = function() return self.db.profile.position.y end,
                set = function(_, v)
                    self.db.profile.position.y = v
                    self:ApplySettings()
                end,
            },

            -- ── Actions ───────────────────────────────────────────
            actionsHeader = {
                order = 60,
                type = "header",
                name = "Actions",
            },
            resetPosition = {
                order = 61,
                type = "execute",
                name = "Reset Position",
                func = function()
                    self.db.profile.position = { point = "CENTER", relPoint = "CENTER", x = 0, y = -200 }
                    if self.frame then
                        local anchorFrame = _G[self.db.profile.anchorParent] or UIParent
                        self.frame:ClearAllPoints()
                        self.frame:SetPoint("CENTER", anchorFrame, "CENTER", 0, -200)
                    end
                    print("|cff00ccff[BetterFreezingTracker]|r Position reset.")
                end,
            },
        },
    }

    return opts
end

-- ============================================================
-- SLASH COMMAND (AceConsole)
-- ============================================================

function FT:HandleSlashCommand(msg)
    msg = (msg or ""):lower():trim()

    if msg == "reset" then
        self.db.profile.position = { point = "CENTER", relPoint = "CENTER", x = 0, y = -200 }
        if self.frame then
            local anchorFrame = _G[self.db.profile.anchorParent] or UIParent
            self.frame:ClearAllPoints()
            self.frame:SetPoint("CENTER", anchorFrame, "CENTER", 0, -200)
        end
        print("|cff00ccff[BetterFreezingTracker]|r Position reset.")

    elseif msg == "lock" then
        self.db.profile.locked = true
        if self.frame then self.frame:SetMovable(false) end
        print("|cff00ccff[BetterFreezingTracker]|r Bar locked.")

    elseif msg == "unlock" then
        self.db.profile.locked = false
        if self.frame then self.frame:SetMovable(true) end
        print("|cff00ccff[BetterFreezingTracker]|r Bar unlocked — drag to move.")

    else
        AceConfigDialog:Open("BetterFreezingTracker")
    end
end
