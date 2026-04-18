-- ============================================================
-- Core/Helpers.lua — Utility functions shared across files
-- ============================================================

local FT = LibStub("AceAddon-3.0"):GetAddon("BetterFreezingTracker")
FT.Util = {}

-- Safe check for valid auraInstanceID (mirrors ArcUI pattern)
-- Secret values ARE valid — they mean the aura exists but is combat-tainted
function FT.Util.HasAuraInstanceID(id)
    if not id then return false end
    local ok, result = pcall(function() return id ~= 0 end)
    if not ok then return true end  -- secret value = aura exists
    return result
end

-- Check if an aura matches Freezing (by spell ID or name)
-- pcall-wrapped: spellId and name can be secret values in combat
function FT.Util.IsFreezingAura(auraData)
    if not auraData then return false end

    local ok, match = pcall(function() return auraData.spellId == FT.FREEZING_SPELL_ID end)
    if ok and match then return true end

    local ok2, match2 = pcall(function()
        return auraData.name and auraData.name:lower() == FT.FREEZING_SPELL_NAME:lower()
    end)
    if ok2 and match2 then return true end

    return false
end

-- Pixel-snap helper (ArcUI pattern): rounds to nearest physical pixel
function FT.Util.PixelSnap(n, effectiveScale)
    local pmult = (768 / (select(2, GetPhysicalScreenSize()) or 768)) / math.max(UIParent:GetEffectiveScale(), 0.001)
    return math.floor(n / pmult + 0.5) * pmult
end

-- Disable WoW's pixel snapping on a texture for crisp rendering (ArcUI pattern)
function FT.Util.CrispTexture(tex)
    if tex and tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
end

-- Deep-copy the BAR_STATE_DEFAULTS table (avoids AceDB reference sharing)
function FT.Util.DeepCopyBarStates(src)
    local copy = {}
    for i, state in ipairs(src) do
        copy[i] = {
            minStacks = state.minStacks,
            color     = { state.color[1], state.color[2], state.color[3], state.color[4] },
            glow      = state.glow,
            glowColor = { state.glowColor[1], state.glowColor[2], state.glowColor[3], state.glowColor[4] },
        }
    end
    return copy
end

-- Returns the matching state table and its index.
-- barStates must be sorted ascending by minStacks.
-- stacks must be a clean Lua number (decoded by ArcDetector before calling).
function FT.Util.ResolveBarState(barStates, stacks)
    local matched = barStates[1]
    local matchedIdx = 1

    for i = 1, #barStates do
        if stacks >= barStates[i].minStacks then
            matched = barStates[i]
            matchedIdx = i
        end
    end

    return matched, matchedIdx
end

-- Apply or remove glow on the main frame
function FT.Util.ApplyGlow(frame, state, stateIndex)
    local LCG = FT.LCG
    if not LCG then return end

    if state.glow and state.glowColor then
        local r, g, b, a = unpack(state.glowColor)
        LCG.PixelGlow_Start(frame, { r, g, b, a }, 8, 0.25, 8, 2, 0, 0, false, "FTStateGlow")
    else
        LCG.PixelGlow_Stop(frame, "FTStateGlow")
    end
end

-- ============================================================
-- PHASE 2: Smooth fill animation helper
-- ============================================================

-- Frame-rate-independent exponential damping step toward a target value.
--   current : current animated value (Lua float)
--   target  : destination value (Lua float — must be a CLEAN value, never a secret)
--   lambda  : decay rate; larger = snappier. Phase 2 uses 20 (~120ms perceived settle).
--   dt      : seconds since last frame (the OnUpdate `elapsed` argument)
-- Returns the new `current`. Same perceived curve at any FPS because
-- e^(-lambda*dt1) * e^(-lambda*dt2) == e^(-lambda*(dt1+dt2)).
-- Source: https://www.rorydriscoll.com/2016/03/07/frame-rate-independent-damping-using-lerp/
--
-- D-04 contract: `target` and `current` MUST be clean Lua numbers. Never feed
-- rawStacks (secret value in combat) into this function — Phase 1's color path
-- depends on the secret-value-aware C++ overlay route staying separate.
function FT.Util.ExpEaseStep(current, target, lambda, dt)
    return current + (target - current) * (1 - math.exp(-lambda * dt))
end
