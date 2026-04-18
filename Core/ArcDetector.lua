-- ============================================================
-- Core/ArcDetector.lua — Combat-safe stack decoding via StatusBar arc pattern
--
-- Problem: auraData.applications is a "secret value" in combat — an opaque
-- taint-safe wrapper. Comparing or printing it causes Lua errors.
--
-- Fix: StatusBar:SetValue() accepts secret values natively in C++.
-- We feed the secret value into tiny invisible StatusBars (one per stack count),
-- then read GetStatusBarTexture():IsShown() — a plain untainted boolean.
-- Walking them gives us the exact stack count as a clean Lua number.
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
local CrispTexture = FT.Util.CrispTexture

local isSecretValue = issecretvalue or function() return false end
local arcDetectors = {}

local function GetArcDetector(parent, threshold)
    if arcDetectors[threshold] then return arcDetectors[threshold] end
    local det = CreateFrame("StatusBar", nil, parent)
    det:SetSize(1, 1)
    det:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    det:SetAlpha(0)
    det:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    det:SetMinMaxValues(threshold - 1, threshold)
    det:EnableMouse(false)
    CrispTexture(det:GetStatusBarTexture())
    arcDetectors[threshold] = det
    return det
end

local function FeedArcDetectors(secretValue, maxVal, parent)
    if not maxVal or maxVal <= 0 or maxVal > 50 or not parent then return end
    for i = 1, maxVal do
        GetArcDetector(parent, i):SetValue(secretValue)
    end
end

local function GetExactCountFromDetectors(maxVal)
    local count = 0
    for i = 1, maxVal do
        local det = arcDetectors[i]
        local tex = det and det:GetStatusBarTexture()
        if tex and tex:IsShown() then
            count = i
        else
            break
        end
    end
    return count
end

FT.ArcDetector = {
    isSecretValue = isSecretValue,
    Feed = FeedArcDetectors,
    GetExactCount = GetExactCountFromDetectors,
}
