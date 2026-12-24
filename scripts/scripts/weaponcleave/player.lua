local ambient = require('openmw.ambient')
local Armor = require('openmw.types').Armor
local ui = require('openmw.ui')
local onShieldBlocked
local consumeRiposteMult
local pm_getCustomHitbox
local I = require('openmw.interfaces')
local function pm_getNativeFlickMult() if I.OpenMWNative and I.OpenMWNative.getMouseVelocity then local v=I.OpenMWNative.getMouseVelocity(); local spd=(v and v.peakSpeed) or 0; if spd > 900 then local mult = 1.0 + math.min(0.20, (spd - 900) / 13000.0); if genSettings:get('showMessages') == true and I.OpenMWNative.setOverlayBanner then I.OpenMWNative.setOverlayBanner(string.format("KINETIC FLICK! %.0f px/s (+%.0f%% DMG)", spd, (mult-1)*100), 1400) end; return mult end end return 1.0 end
local function pm_nativeRumble(l, r, ms) if I.OpenMWNative and I.OpenMWNative.rumble then I.OpenMWNative.rumble(l, r, ms) end end
local pm_physSeq = 0
local function pm_nativeShockwave(yaw, speed, zVel)
    if I.OpenMWNative and (I.OpenMWNative.version or 0) >= 12 and I.OpenMWNative.spawnPhysicsBody then
        pm_physSeq = pm_physSeq + 1
        local p = self.position
        I.OpenMWNative.spawnPhysicsBody("pam_hit_" .. tostring(pm_physSeq), p.x, p.y, p.z + 95, math.sin(yaw) * speed, math.cos(yaw) * speed, zVel, -980, p.z)
    end
end
local function pm_profBegin(tag)
    if I.OpenMWNative and (I.OpenMWNative.version or 0) >= 10 and I.OpenMWNative.beginProfile then I.OpenMWNative.beginProfile(tag) end
end
local function pm_profEnd(tag)
    if I.OpenMWNative and (I.OpenMWNative.version or 0) >= 10 and I.OpenMWNative.endProfile then I.OpenMWNative.endProfile(tag) end
end
local self = require('openmw.self')
local nearby = require('openmw.nearby')
local types = require('openmw.types')
local core = require('openmw.core')
local input = require('openmw.input')
local animation = require('openmw.animation')
local storage = require('openmw.storage')
local util = require('openmw.util')
local okCam, camera = pcall(require, 'openmw.camera'); if not okCam then camera = nil end

local Actor, Weapon = types.Actor, types.Weapon
local settings = storage.playerSection('SettingsWeaponCleave')
local betaSettings = storage.playerSection('SettingsKineticBeta')
local genSettings = storage.playerSection('SettingsBodyWeakpointsGeneral')
local function getBeta(key, fallback)
    local v = betaSettings:get(key)
    if v == nil then return fallback end
    return v
end

local pm_slipCounterUntil = 0
local pm_slipCooldownUntil = 0
local pm_enemySwingTracker = {}
local riposteExpiresAt = 0
local pm_momentumStacks = 0
local pm_stingDuration = 0.16
local pm_lastClashTime = -10
local pm_lastSwingEndTime = -10
local pm_lastTargetHitTime = {}
local pm_rayIgnoreList = nil
local pm_fatigueSprintLocked = false

local function pm_sendKineticFX(pos, fxType, hitstop)
    core.sendGlobalEvent('PM_KineticFX', {
        pos = pos,
        fxType = fxType,
        sparks = getBeta('enableHitSparks', true),
        hitstop = (hitstop == true) and getBeta('enableHitstop', false),
    })
end

local function pm_isProtectedAllyInCombat(target)
    local hasFriendlyMod = interfaces and (interfaces.FriendlierFire ~= nil or interfaces.BestFriendsForever ~= nil)
    if not getBeta('enableAllySafeCleave', true) and not hasFriendlyMod then return false end
    if not target or not target:isValid() or target.id == self.id then return false end
    if not types.NPC.objectIsInstance(target) and not types.Creature.objectIsInstance(target) then return false end

    -- Only active when at least one other hostile actor is engaged nearby (preserves out-of-combat ghost/summon hitting)
    local hasHostileCombat = false
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act.id ~= target.id and act:isValid() and not Actor.isDead(act) then
            if (act.position - self.position):length() <= 650 and Actor.getStance(act) ~= Actor.STANCE.Nothing then
                hasHostileCombat = true
                break
            end
        end
    end
    if not hasHostileCombat then return false end

    -- Check if target is friendly/neutral (not in weapon/spell hostile stance toward player)
    if types.NPC.objectIsInstance(target) then
        local disp = types.NPC.getDisposition and types.NPC.getDisposition(target, self) or 50
        if disp >= 45 and Actor.getStance(target) == Actor.STANCE.Nothing then
            return true
        end
    end
    -- Protect active followers/summons whose record/AI is allied
    local recId = tostring(target.recordId or ""):lower()
    if string.find(recId, "summon", 1, true) or string.find(recId, "_follower", 1, true) or string.find(recId, "companion", 1, true) then
        return true
    end
    return false
end

local pm_lastBetaSync = 0

pcall(function()
    if async and async.callback then
        settings:subscribe(async:callback(function()
            pm_lastBetaSync = -99
        end))
    end
end)

local function pm_syncBetaFlagsToActors(now)
    if (now - pm_lastBetaSync) < 1.0 then return end
    pm_lastBetaSync = now
    local flags = {
        enableBladeClash = getBeta('enableBladeClash', true),
        enableMomentumPoise = getBeta('enableMomentumPoise', true),
        enableHandleStrikes = getBeta('enableHandleStrikes', true),
        enableSlipCounter1H = getBeta('enableSlipCounter1H', true),
        enableShieldRimSkim = getBeta('enableShieldRimSkim', true),
        enableLimbTrauma = getBeta('enableLimbTrauma', true),
        enableSpellKnockback = getBeta('enableSpellKnockback', true),
        enableHitSparks = getBeta('enableHitSparks', true),
        enableHitstop = getBeta('enableHitstop', false), masterModEnabled = (genSettings:get('masterModEnabled') ~= false),
    }
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act:isValid() and (act.position - self.position):length() <= 2500 then
            act:sendEvent('PM_SyncBetaFlags', flags)
        end
    end
end
local pm_appliedBurdenAmt = 0
local pm_swingDragAmt = 0
local pm_swingDragTimer = 0
local function pm_clearWeaponBurden()
    if pm_appliedBurdenAmt <= 0 then return end
    local spd = Actor.stats and Actor.stats.attributes and Actor.stats.attributes.speed(self)
    if spd then
        spd.modifier = (spd.modifier or 0) + pm_appliedBurdenAmt
    end
    pm_appliedBurdenAmt = 0
end

local PM_DAGGER_MIN_HOLD_PLAYER = 0.40
local PM_1H_CLEAVE_RANGE = 102

local DAGGER_KEYWORDS = { "dagger", "dirk", "stiletto", "knife", "shank", "tanto" }

local function pm_isDaggerWeaponPlayer(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return false end
    local rec = Weapon.record(weapon)
    if not rec or rec.type ~= Weapon.TYPE.ShortBladeOneHand then return false end
    local idLower = string.lower((rec.id or "") .. " " .. (rec.name or ""))
    for _, kw in ipairs(DAGGER_KEYWORDS) do
        if string.find(idLower, kw, 1, true) ~= nil then return true end
    end
    return false
end

local function pm_isOneHandCleaveWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return false end
    if pm_isDaggerWeaponPlayer(weapon) then return false end
    local rec = Weapon.record(weapon)
    if not rec then return false end
    local wt = rec.type
    return wt == Weapon.TYPE.ShortBladeOneHand
        or wt == Weapon.TYPE.LongBladeOneHand
        or wt == Weapon.TYPE.BluntOneHand
        or wt == Weapon.TYPE.AxeOneHand
end

local BASE_REACH = 128
local MIN_DAMAGE = 1

local TWO_HAND_ANIM_GROUPS = {
    'weapontwohand',
    'weapontwowide',
    'weapononehand',
}

local activeSwing = nil
local wasAttackHeld = false
local wasInWeaponStance = false
local stanceReadyTime = 0
local windupStart = 0
local lastChargeDuration = 0

local function isStaffWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return false end
    local rec = Weapon.record(weapon)
    return rec and rec.type == Weapon.TYPE.BluntTwoWide
end
local pendingRelease = nil
local lastSwingStartTime = -100
    lastChargeDuration = 0

local function getSetting(key, fallback)
    local val = settings:get(key)
    if val == nil then return fallback end
    return val
end

local function isUsePressed()
    local ok, pressed = pcall(input.isActionPressed, input.ACTION.Use)
    if ok then return pressed end
    return (self.controls.use or 0) > 0
end

local function isTwoHandAnimPlaying()
    local anyApiWorked = false
    for _, group in ipairs(TWO_HAND_ANIM_GROUPS) do
        local okPlay, playing = pcall(animation.isPlaying, self, group)
        if okPlay then
            anyApiWorked = true
            if playing then
                return true
            end
        end
    end
    return not anyApiWorked
end

local function normalizeAngle(a)
    while a > math.pi do a = a - (2 * math.pi) end
    while a < -math.pi do a = a + (2 * math.pi) end
    return a
end

local function getReach(weapon)
    local buffer = getSetting('reachBuffer', 30)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return BASE_REACH + buffer
    end
    local gen = PM_GENERATED_HITBOXES and PM_GENERATED_HITBOXES[string.lower(tostring(weapon.recordId or ''))]
    if gen and gen.reachUnits then
        return (gen.reachUnits - 28.0) + buffer
    end
    local gen = pm_getCustomHitbox(weapon)
    if gen and gen.reachUnits then return (gen.reachUnits - 28.0) + buffer end
    local rec = Weapon.record(weapon)
    return (BASE_REACH * ((rec and rec.reach) or 1.0)) + buffer
end

 function isTwoHandedMeleeWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return false
    end
    local rec = Weapon.record(weapon)
    if not rec then return false end
    local wt = rec.type
    return wt == Weapon.TYPE.LongBladeTwoHand
        or wt == Weapon.TYPE.BluntTwoClose
        or wt == Weapon.TYPE.AxeTwoHand
end

local function isSingleTargetDragWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return false
    end
    local rec = Weapon.record(weapon)
    if not rec then return false end
    return rec.type == Weapon.TYPE.SpearTwoWide or rec.type == Weapon.TYPE.BluntTwoWide
end

local function isDragEligibleWeapon(weapon)
    return isTwoHandedMeleeWeapon(weapon) or isSingleTargetDragWeapon(weapon) or pm_isOneHandCleaveWeapon(weapon)
end

local function getWeightFactor(weapon)
    if not getSetting('weightScaling', true) then
        return 0.5
    end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return 0.5
    end
    local rec = Weapon.record(weapon)
    local weight = (rec and rec.weight) or 30
    return math.min(1.0, math.max(0.0, (weight - 10) / 65))
end

local function getHeavyWeaponSwingMult(weapon)
    if not getSetting('sweetSpotsEnabled', true) then return 1.0 end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return 1.0 end
    local rec = Weapon.record(weapon)
    local weight = (rec and rec.weight) or 0
    if weight <= 30 then
        return 1.0
    end

    local okStr, strStat = pcall(function() return types.Actor.stats.attributes.strength(self) end)
    local strVal = (okStr and strStat and strStat.modified) or 50

    local excessWeightFactor = math.min(1.25, math.max(0.85, 0.85 + ((weight - 30.0) / 100.0)))
    local basePenaltyAt50 = 0.50 * excessWeightFactor

    local t = (strVal - 50.0) / 50.0
    local mult = (1.0 + basePenaltyAt50) - (basePenaltyAt50 * t)
    return math.min(1.85, math.max(0.90, mult))
end

local function getAttributeRecoveryMult()
    local okSpd, spdStat = pcall(function() return types.Actor.stats.attributes.speed(self) end)
    local okAgi, agiStat = pcall(function() return types.Actor.stats.attributes.agility(self) end)
    local spd = (okSpd and spdStat and spdStat.modified) or 50
    local agi = (okAgi and agiStat and agiStat.modified) or 50
    local avg = (spd + agi) * 0.5
    local mult = 1.0 - ((avg - 50.0) * 0.005)
    return math.min(1.30, math.max(0.60, mult))
end

local EARLY_TIER_PATTERNS = { "iron", "steel", "imperial", "chitin", "silver", "nordic" }

local function isEarlyMetalWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return false end
    local id = string.lower(tostring(weapon.recordId or ""))
    for _, pat in ipairs(EARLY_TIER_PATTERNS) do
        if string.find(id, pat, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function getWeaponCooldownMult(weapon)
    local attrMult = getAttributeRecoveryMult()
    local heavyMult = getHeavyWeaponSwingMult(weapon)
    if not getSetting('sweetSpotsEnabled', true) then return attrMult * heavyMult end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return attrMult * heavyMult end
    local rec = Weapon.record(weapon)
    if not rec then return attrMult * heavyMult end
    local wt = rec.type
    local classMult = 1.0
    if wt == Weapon.TYPE.SpearTwoWide then
        classMult = 0.55
    elseif wt == Weapon.TYPE.BluntTwoWide then
        classMult = 0.80
    elseif wt == Weapon.TYPE.LongBladeTwoHand then
        classMult = 0.86
    elseif wt == Weapon.TYPE.AxeTwoHand then
        classMult = 0.94
    elseif wt == Weapon.TYPE.BluntTwoClose then
        classMult = 1.12
    end
    return classMult * attrMult * heavyMult
end

local function getWeaponClassDecayOffset(weapon)
    if not getSetting('sweetSpotsEnabled', true) then return 0.0 end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return 0.0 end
    local rec = Weapon.record(weapon)
    if not rec then return 0.0 end
    local wt = rec.type
    if wt == Weapon.TYPE.BluntTwoClose then
        return -0.22
    elseif wt == Weapon.TYPE.BluntTwoWide then
        return -0.18
    elseif wt == Weapon.TYPE.SpearTwoWide then
        return -0.15
    elseif wt == Weapon.TYPE.AxeTwoHand then
        return 0.04
    elseif wt == Weapon.TYPE.LongBladeTwoHand then
        return 0.10
    end
    return 0.0
end

local function getArmorPenPowerMult(wt)
    local okStr, strStat = pcall(function() return types.Actor.stats.attributes.strength(self) end)
    local strVal = (okStr and strStat and strStat.modified) or 50
    local strMult = math.min(1.75, math.max(0.50, 0.50 + (strVal / 100.0)))

    local skillVal = 50
    if wt == Weapon.TYPE.AxeTwoHand then
        local okSk, sk = pcall(function() return types.NPC.stats.skills.axe(self) end)
        skillVal = (okSk and sk and sk.modified) or 50
    elseif wt == Weapon.TYPE.BluntTwoClose then
        local okSk, sk = pcall(function() return types.NPC.stats.skills.bluntweapon(self) end)
        skillVal = (okSk and sk and sk.modified) or 50
    end
    local skillMult = math.min(1.60, math.max(0.50, 0.50 + (skillVal / 100.0)))

    return strMult * skillMult
end

local okGenHb, PM_GENERATED_HITBOXES = pcall(require, 'scripts.weaponcleave.weapon_hitboxes_generated')
if not okGenHb or type(PM_GENERATED_HITBOXES) ~= 'table' then
    PM_GENERATED_HITBOXES = {}
end
local WEAPON_SEGMENT_PROFILES = {
    [Weapon.TYPE.ShortBladeOneHand] = {
        hiltMax = 0.22, tipMin = 0.78,
        hiltDmg = 0.55, hiltFatigue = 14, hiltPush = 24.0, hiltPoise = 16,
        midDmg  = 1.02, midFatigue  = 2,  midPen   = 0.0,
        tipDmg  = 1.24, tipFatigue  = 8,  tipPen   = 0.22,
    },
    [Weapon.TYPE.LongBladeOneHand] = {
        hiltMax = 0.26, tipMin = 0.74,
        hiltDmg = 0.52, hiltFatigue = 18, hiltPush = 30.0, hiltPoise = 20,
        midDmg  = 1.00, midFatigue  = 4,  midPen   = 0.0,
        tipDmg  = 1.20, tipFatigue  = 10, tipPen   = 0.16,
    },
    [Weapon.TYPE.LongBladeTwoHand] = {
        hiltMax = 0.28, tipMin = 0.70,
        hiltDmg = 0.50, hiltFatigue = 24, hiltPush = 40.0, hiltPoise = 28,
        midDmg  = 0.96, midFatigue  = 6,  midPen   = 0.05,
        tipDmg  = 1.22, tipFatigue  = 12, tipPen   = 0.18,
    },
    [Weapon.TYPE.AxeOneHand] = {
        hiltMax = 0.32, tipMin = 0.74,
        hiltDmg = 0.50, hiltFatigue = 18, hiltPush = 30.0, hiltPoise = 22,
        midDmg  = 0.74, midFatigue  = 10, midPen   = 0.05,
        tipDmg  = 1.26, tipFatigue  = 12, tipPen   = 0.24,
    },
    [Weapon.TYPE.AxeTwoHand] = {
        hiltMax = 0.35, tipMin = 0.72,
        hiltDmg = 0.50, hiltFatigue = 24, hiltPush = 42.0, hiltPoise = 30,
        midDmg  = 0.68, midFatigue  = 14, midPen   = 0.08,
        tipDmg  = 1.28, tipFatigue  = 14, tipPen   = 0.30,
    },
    [Weapon.TYPE.BluntOneHand] = {
        hiltMax = 0.30, tipMin = 0.72,
        hiltDmg = 0.52, hiltFatigue = 20, hiltPush = 32.0, hiltPoise = 24,
        midDmg  = 0.76, midFatigue  = 12, midPen   = 0.10,
        tipDmg  = 1.24, tipFatigue  = 16, tipPen   = 0.28,
    },
    [Weapon.TYPE.BluntTwoClose] = {
        hiltMax = 0.35, tipMin = 0.70,
        hiltDmg = 0.50, hiltFatigue = 26, hiltPush = 44.0, hiltPoise = 32,
        midDmg  = 0.65, midFatigue  = 16, midPen   = 0.12,
        tipDmg  = 1.28, tipFatigue  = 20, tipPen   = 0.35,
    },
    [Weapon.TYPE.BluntTwoWide] = {
        hiltMax = 0.25, tipMin = 0.75,
        hiltDmg = 0.55, hiltFatigue = 22, hiltPush = 38.0, hiltPoise = 26,
        midDmg  = 0.96, midFatigue  = 16, midPen   = 0.05,
        tipDmg  = 1.16, tipFatigue  = 24, tipPen   = 0.12,
    },
    [Weapon.TYPE.SpearTwoWide] = {
        hiltMax = 0.32, tipMin = 0.78,
        hiltDmg = 0.50, hiltFatigue = 22, hiltPush = 40.0, hiltPoise = 28,
        midDmg  = 0.60, midFatigue  = 14, midPen   = 0.05,
        tipDmg  = 1.30, tipFatigue  = 14, tipPen   = 0.25,
    },
}

local pm_dynamicHitboxCache = {}
pm_getCustomHitbox = function(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return nil end
    local recId = string.lower(tostring(weapon.recordId or ''))
    if recId ~= '' and pm_dynamicHitboxCache[recId] then
        return pm_dynamicHitboxCache[recId]
    end
    local rec = Weapon.record(weapon)
    if not rec then return nil end

    local wt = rec.type
    local reach = (rec.reach and rec.reach > 0.1) and rec.reach or 1.0
    local weight = rec.weight or 5.0
    local reachUnits = (BASE_REACH * reach) + 28.0
    local hasStar = string.find(recId, 'star', 1, true) ~= nil
    local hasDart = string.find(recId, 'dart', 1, true) ~= nil
    local hasRapier = (string.find(recId, 'rapier', 1, true) ~= nil) or (string.find(recId, 'estoc', 1, true) ~= nil) or (string.find(recId, 'foil', 1, true) ~= nil)
    local hasKatana = (string.find(recId, 'katana', 1, true) ~= nil) or (string.find(recId, 'wakizashi', 1, true) ~= nil)

    if wt == Weapon.TYPE.MarksmanBow or wt == Weapon.TYPE.MarksmanCrossbow or wt == Weapon.TYPE.MarksmanThrown then
        local r = (wt == Weapon.TYPE.MarksmanBow) and 10.0 or ((wt == Weapon.TYPE.MarksmanCrossbow) and 9.0 or (hasStar and 15.0 or (hasDart and 8.5 or 11.5)))
        local out = { isRanged = true, projRadius = r }
        if recId ~= '' then pm_dynamicHitboxCache[recId] = out end
        return out
    end

    local base = WEAPON_SEGMENT_PROFILES[wt]
    if not base then return nil end

    local cMax = math.max(rec.chopMaxDamage or 0, rec.slashMaxDamage or 0)
    local isThrustDom = ((rec.thrustMaxDamage or 0) > cMax + 3)
    local coneCos = 0.88
    if wt == Weapon.TYPE.SpearTwoWide or hasRapier or isThrustDom then coneCos = 0.94
    elseif wt == Weapon.TYPE.ShortBladeOneHand then coneCos = 0.92
    elseif wt == Weapon.TYPE.LongBladeTwoHand or wt == Weapon.TYPE.AxeTwoHand then coneCos = 0.84
    elseif wt == Weapon.TYPE.BluntTwoClose then coneCos = 0.85
    elseif wt == Weapon.TYPE.BluntTwoWide then coneCos = 0.86 end

    local hiltMax = hasRapier and 0.20 or base.hiltMax
    local tipMin = hasRapier and 0.72 or (hasKatana and math.max(0.64, base.tipMin - 0.06) or base.tipMin)
    local balance = weight / reach
    if balance > 24.0 then
        hiltMax = math.min(0.40, hiltMax + 0.03)
        tipMin = math.max(0.62, tipMin - 0.02)
    elseif balance < 8.0 then
        hiltMax = math.max(0.16, hiltMax - 0.02)
    end

    local out = {
        reachUnits = reachUnits, coneCos = coneCos, hiltMax = hiltMax, tipMin = tipMin,
        hiltDmg = base.hiltDmg, hiltFatigue = base.hiltFatigue, hiltPush = base.hiltPush, hiltPoise = base.hiltPoise,
        midDmg = base.midDmg, midFatigue = base.midFatigue, midPen = base.midPen,
        tipDmg = hasKatana and (base.tipDmg + 0.04) or base.tipDmg,
        tipFatigue = base.tipFatigue,
        tipPen = hasRapier and math.max(base.tipPen, 0.26) or base.tipPen,
    }
    if recId ~= '' then pm_dynamicHitboxCache[recId] = out end
    return out
end

local function getSweetSpotProfile(weapon, dist, maxRange, isFirstTarget)
    if not getSetting('sweetSpotsEnabled', true) then
        if pm_isDaggerWeaponPlayer(weapon) and lastChargeDuration >= PM_DAGGER_MIN_HOLD_PLAYER then
            return 1.15, 0, 0.30, 'tip', nil
        end
        return 1.0, 0, 0.0, 'mid', nil
    end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return 1.0, 0, 0.0, 'mid', nil
    end
    local rec = Weapon.record(weapon)
    if not rec then return 1.0, 0, 0.0, 'mid', nil end

    local prof = pm_getCustomHitbox(weapon) or WEAPON_SEGMENT_PROFILES[rec.type]
    if not prof then
        return 1.0, 0, 0.0, 'mid', nil
    end

    local ratio = math.max(0.0, math.min(1.0, dist / math.max(1, maxRange)))
    local scale = math.max(0.0, getSetting('sweetSpotScale', 1.0))
    local penMult = getArmorPenPowerMult(rec.type)

    local effHiltMax = math.min(prof.hiltMax or 0.30, 0.28)
    local effTipMin = math.min(prof.tipMin or 0.65, 0.58)
    if ratio <= effHiltMax then
        return prof.hiltDmg, math.floor(prof.hiltFatigue * scale + 0.5), 0.0, 'hilt', prof
    elseif ratio >= effTipMin then
        local bonus = (prof.tipDmg - 1.0) * (isFirstTarget and 1.0 or 0.55)
        local pen = math.min(0.85, prof.tipPen * scale * penMult)
        return 1.0 + (bonus * scale), math.floor(prof.tipFatigue * scale + 0.5), pen, 'tip', prof
    else
        local midAdj = 1.0 + ((prof.midDmg - 1.0) * scale)
        local pen = math.min(0.85, prof.midPen * scale * penMult)
        return math.max(0.45, midAdj), math.floor(prof.midFatigue * scale + 0.5), pen, 'mid', prof
    end
end

local function getEffectiveDecay(weapon)
    local baseDecay = getSetting('damageDecay', 0.65)
    if not getSetting('weightScaling', true) then
        return baseDecay
    end
    local wf = getWeightFactor(weapon)
    local earlyBonus = isEarlyMetalWeapon(weapon) and 0.06 or 0.0
    local adjusted = baseDecay + ((wf - 0.5) * 0.36) + earlyBonus + getWeaponClassDecayOffset(weapon)
    return math.min(0.92, math.max(0.12, adjusted))
end

local function getEffectiveSlowAndFatigue(weapon)
    local baseFatigue = getSetting('fatiguePerHit', 5)
    local baseSlow = getSetting('slowPerStack', 12)
    if not getSetting('weightScaling', true) then
        return baseFatigue, baseSlow
    end
    local wf = getWeightFactor(weapon)
    local heavyMult = 0.70 + (wf * 0.80)
    local metalFatigueRelief = isEarlyMetalWeapon(weapon) and 1 or 0
    local metalSlowRelief = isEarlyMetalWeapon(weapon) and 2 or 0
    return math.max(1, math.floor(baseFatigue * heavyMult + 0.5) - metalFatigueRelief),
           math.max(0, math.floor(baseSlow * heavyMult + 0.5) - metalSlowRelief)
end

local function getWhiffBaseDamage(weapon, charge)
    local rec = (weapon and weapon:isValid() and Weapon.objectIsInstance(weapon)) and Weapon.record(weapon) or nil
    if not rec then
        return 6
    end
    local minDmg, maxDmg
    if rec.type == Weapon.TYPE.SpearTwoWide then
        minDmg = rec.thrustMinDamage or rec.slashMinDamage or rec.chopMinDamage or 4
        maxDmg = rec.thrustMaxDamage or rec.slashMaxDamage or rec.chopMaxDamage or minDmg
    else
        minDmg = rec.slashMinDamage or rec.chopMinDamage or rec.thrustMinDamage or 4
        maxDmg = rec.slashMaxDamage or rec.chopMaxDamage or rec.thrustMaxDamage or minDmg
    end
    return math.max(4, math.floor(minDmg + ((maxDmg - minDmg) * charge)))
end

local function isInSweptArc(targetYaw, prevYaw, currYaw, coneCos)
    local halfCone = math.acos(math.max(-1, math.min(1, coneCos)))
    if math.abs(normalizeAngle(targetYaw - currYaw)) <= halfCone then
        return true
    end
    local delta = normalizeAngle(currYaw - prevYaw)
    if math.abs(delta) > 0.01 then
        local rel = normalizeAngle(targetYaw - prevYaw)
        if delta > 0 then
            return rel >= -halfCone and rel <= (delta + halfCone)
        else
            return rel <= halfCone and rel >= (delta - halfCone)
        end
    end
    return false
end

local function pm_getFatigueFormFactor()
    if not getSetting('fatigueFormEnabled', true) then return 1.0 end
    local okF, fat = pcall(function() return Actor.stats.dynamic.fatigue(self) end)
    if not okF or not fat or not fat.base or fat.base <= 0 then return 1.0 end
    local ratio = (fat.current or 0) / fat.base
    if ratio >= 0.25 then return 1.0 end
    return math.max(0.0, ratio / 0.25)
end
local pm_stingTimer = 0
local pm_stingPitch = 0
local pm_stingRoll  = 0

local function pm_triggerHandSting(weapon, isWallHit)
    local scale = math.max(0.0, getSetting('impactRecoilScale', 1.0))
    if scale <= 0.0 then return end
    local wf = getWeightFactor(weapon)
    local heavyMult = getHeavyWeaponSwingMult(weapon)
    local attrMult = getAttributeRecoveryMult()
    local formFactor = pm_getFatigueFormFactor()
    local exhaustedMult = 1.0 + ((1.0 - formFactor) * 0.35)
    local shockMag = math.min(2.4, (0.55 + wf * 0.95) * heavyMult * attrMult * scale * exhaustedMult)

    local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(weapon)
    local fatCost = math.max(2, math.floor((fatiguePerHit * (isWallHit and 1.45 or 0.90) * shockMag) + 0.5))
    local fatigue = Actor.stats.dynamic.fatigue(self)
    fatigue.current = math.max(0, fatigue.current - fatCost)

    local dragStacks = isWallHit and math.max(1, math.floor(1 + wf * scale + 0.3)) or 1
    core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
        player = self,
        extraHits = dragStacks,
        slowPerStack = math.max(4, math.floor(slowPerStack * shockMag + 0.5)),
    })

    if isWallHit then
        pcall(core.sound.playSound3d, 'Heavy Armor Hit', self, { volume = math.min(1.0, 0.70 + wf * 0.30), pitch = 1.22 - (wf * 0.18) })
        pm_nativeRumble(math.min(1.0, 0.55 + wf * 0.45), math.min(1.0, 0.65 + wf * 0.35), 165)
        pm_stingTimer = 0.24; pm_stingDuration = 0.24
        pm_stingPitch = -0.055 * shockMag
        pm_stingRoll  = ((math.random() < 0.5) and -1 or 1) * 0.045 * shockMag
        if genSettings:get('showMessages') == true and I.OpenMWNative and I.OpenMWNative.setOverlayBanner then
            I.OpenMWNative.setOverlayBanner("IMPACT SHOCK! Blade jarred on stone", 950)
        end
    else
        local whiffPitch = math.max(0.68, 0.96 - (wf * 0.22))
        pcall(core.sound.playSound3d, 'SwishL', self, { volume = math.min(1.0, 0.65 + wf * 0.35), pitch = whiffPitch })
        if formFactor < 0.75 then
            pcall(core.sound.playSound3d, 'Body Fall Medium', self, { volume = 0.32 * (1.0 - formFactor), pitch = 0.82 })
        end
        pm_nativeRumble(0.25 * shockMag, 0.35 * shockMag, 90)
        pm_stingTimer = 0.16; pm_stingDuration = 0.16
        pm_stingPitch = 0.032 * shockMag
        pm_stingRoll  = ((math.random() < 0.5) and -1 or 1) * 0.015 * shockMag
    end
end

local function pm_updateHandSting(dt)
    if pm_stingTimer <= 0 then return end
    pm_stingTimer = math.max(0, pm_stingTimer - dt)
    if camera and camera.setExtraPitch and camera.setExtraRoll then
        local linear = pm_stingTimer / math.max(0.01, pm_stingDuration)
        local ease = linear * linear
        pcall(camera.setExtraPitch, pm_stingPitch * ease)
        pcall(camera.setExtraRoll, pm_stingRoll * ease)
    end
end

local function pm_isSolidObstacle(hitObj)
    if not hitObj then return true end
    if types.Static and types.Static.objectIsInstance(hitObj) then return true end
    if types.Door and types.Door.objectIsInstance(hitObj) then return true end
    if types.Container and types.Container.objectIsInstance(hitObj) then return true end
    return false
end

local okGenCrea, PM_GEN_CREA_BOXES = pcall(require, 'scripts.weaponcleave.creature_hitboxes_generated')
local pm_genCreatures = (okGenCrea and type(PM_GEN_CREA_BOXES) == 'table' and PM_GEN_CREA_BOXES.creatures) or {}
local pm_genRaces     = (okGenCrea and type(PM_GEN_CREA_BOXES) == 'table' and PM_GEN_CREA_BOXES.races) or {}
local pm_genNpcs      = (okGenCrea and type(PM_GEN_CREA_BOXES) == 'table' and PM_GEN_CREA_BOXES.npcs) or {}
local function pm_isSaneExtent(v, maxVal)
    return type(v) == 'number' and v == v and v > 1.0 and v <= maxVal
end
local function pm_clampFallbackBounds(fx, fy, fz, s)
    local cx = pm_isSaneExtent(fx, 260.0) and fx or (18.0 * s)
    local cy = pm_isSaneExtent(fy, 260.0) and fy or (18.0 * s)
    local cz = pm_isSaneExtent(fz, 320.0) and fz or (62.0 * s)
    return cx, cy, cz
end
local function pm_resolveExactEntityBounds(actor, fallbackHx, fallbackHy, fallbackHz)
    local s = math.max(0.1, actor.scale or 1.0)
    fallbackHx, fallbackHy, fallbackHz = pm_clampFallbackBounds(fallbackHx, fallbackHy, fallbackHz, s)
    local recId = string.lower(tostring(actor.recordId or ''))
    if types.NPC.objectIsInstance(actor) then
        local nProf = pm_genNpcs[recId]
        if nProf and pm_isSaneExtent(nProf.hx, 220.0) and pm_isSaneExtent(nProf.hy, 220.0) and pm_isSaneExtent(nProf.hz, 260.0) then
            return math.max(5.0, nProf.hx * s), math.max(5.0, nProf.hy * s), math.max(8.0, nProf.hz * s)
        end
        local nRec = types.NPC.record(actor)
        local rId = nRec and string.lower(tostring(nRec.race or '')) or ''
        local rProf = pm_genRaces[rId]
        if rProf then
            local isFem = (nRec and nRec.isMale == false)
            local rhx = isFem and rProf.fHx or rProf.mHx
            local rhy = isFem and rProf.fHy or rProf.mHy
            local rhz = isFem and rProf.fHz or rProf.mHz
            if pm_isSaneExtent(rhx, 220.0) and pm_isSaneExtent(rhy, 220.0) and pm_isSaneExtent(rhz, 260.0) then
                return rhx * s, rhy * s, rhz * s
            end
        end
        return fallbackHx * 0.80, fallbackHy * 0.80, fallbackHz
    elseif types.Creature.objectIsInstance(actor) then
        if string.find(recId, 'goblin', 1, true) ~= nil or string.find(recId, '_gob', 1, true) ~= nil or string.find(recId, 'riekling', 1, true) ~= nil then
            return 16.0 * s, 16.0 * s, 56.0 * s
        end
        local cProf = pm_genCreatures[recId]
        if cProf and pm_isSaneExtent(cProf.hx, 260.0) and pm_isSaneExtent(cProf.hy, 260.0) and pm_isSaneExtent(cProf.hz, 320.0) then
            return math.max(5.0, cProf.hx * s), math.max(5.0, cProf.hy * s), math.max(8.0, cProf.hz * s)
        end
        local isNetch = string.find(recId, 'netch', 1, true) ~= nil
        local isLowWide = (string.find(recId, 'spider', 1, true) ~= nil) or (string.find(recId, 'crab', 1, true) ~= nil) or (string.find(recId, 'scrib', 1, true) ~= nil) or (string.find(recId, 'guar', 1, true) ~= nil) or (string.find(recId, 'alit', 1, true) ~= nil) or (string.find(recId, 'kagouti', 1, true) ~= nil)
        if isNetch then return fallbackHx * 0.44, fallbackHy * 0.44, fallbackHz * 0.88 end
        if isLowWide then return fallbackHx * 0.56, fallbackHy * 0.56, fallbackHz * 0.85 end
        return fallbackHx * 0.72, fallbackHy * 0.72, fallbackHz
    end
    return fallbackHx, fallbackHy, fallbackHz
end
local pm_equipBoxCache = {}
local function pm_getEquipmentHitboxExpansion(actor, hx, hy, hz)
    if not actor or not actor:isValid() then
        return hx, hy, hz
    end
    local nowEq = core.getSimulationTime()
    local cachedEq = pm_equipBoxCache[actor.id]
    if cachedEq and (nowEq - cachedEq.t) < 1.0 then
        return hx + cachedEq.addHoriz, hy + cachedEq.addHoriz, hz + cachedEq.addHz
    end
    if types.Creature.objectIsInstance(actor) then
        local sc = math.max(0.4, actor.scale or 1.0)
        local addH, addZ = 0.0, 0.0
        if hz < 28.0 then
            -- Low crawlers (mudcrab, rat, scrib, kwama forager): compact width, slightly raised floor-clearance height
            addH = (math.max(12.0 * sc, hx * 0.82)) - hx
            addZ = (math.max(15.0 * sc, hz)) - hz
        elseif hx > (hy * 1.45) then
            -- Flyers (cliff racer, winged twilight): trim wide empty wingtip air while keeping body crisp
            addH = (hx * 0.68) - hx
            addZ = (hz * 0.88) - hz
        elseif math.max(hx, hy) > (hz * 0.95) then
            -- Quadrupeds & beasts (guar, kagouti, nix-hound, alit, wolf): trim tail/air bloat
            addH = (hx * 0.82) - hx
            addZ = (hz * 0.88) - hz
        elseif hz >= 78.0 or sc >= 1.25 then
            -- Bulky giants & heavy constructs (ogrim, centurion, daedroth): trim animation bloat for fair silhouette
            addH = (hx * 0.80) - hx
            addZ = (hz * 0.86) - hz
        else
            -- Bipedal creatures (dremora, golden saint, skeleton, goblin): match true humanoid 16x64 proportions
            addH = (16.0 * sc) - hx
            addZ = (64.0 * sc) - hz
        end
        pm_equipBoxCache[actor.id] = { t = nowEq, addHoriz = addH, addHz = addZ }
        return hx + addH, hy + addH, hz + addZ
    end
    if not types.NPC.objectIsInstance(actor) then
        pm_equipBoxCache[actor.id] = { t = nowEq, addHoriz = 0.0, addHz = 0.0 }
        return hx, hy, hz
    end
    local sNpc = math.max(0.5, actor.scale or 1.0)
    local addHoriz = (16.0 * sNpc) - hx
    local addHz = (64.0 * sNpc) - hz

    local cuirass = Actor.getEquipment(actor, Actor.EQUIPMENT_SLOT.Cuirass)
    if cuirass and cuirass:isValid() and Armor.objectIsInstance(cuirass) then
        local cRec = Armor.record(cuirass)
        local cWt = (cRec and cRec.weight) or 0
        local cAr = (cRec and cRec.baseArmor) or 0
        if cWt >= 24 or cAr >= 45 then addHoriz = addHoriz + 1.6
        elseif cWt >= 12 or cAr >= 25 then addHoriz = addHoriz + 0.9
        else addHoriz = addHoriz + 0.3 end
    end

    local lPauld = Actor.getEquipment(actor, Actor.EQUIPMENT_SLOT.LeftPauldron)
    local rPauld = Actor.getEquipment(actor, Actor.EQUIPMENT_SLOT.RightPauldron)
    local pCount = ((lPauld and lPauld:isValid()) and 1 or 0) + ((rPauld and rPauld:isValid()) and 1 or 0)
    if pCount > 0 then
        local sampleP = (lPauld and lPauld:isValid()) and lPauld or rPauld
        local pRec = Armor.objectIsInstance(sampleP) and Armor.record(sampleP) or nil
        local pWt = (pRec and pRec.weight) or 0
        addHoriz = addHoriz + ((pWt >= 8) and (0.7 * pCount) or (0.35 * pCount))
    end

    local helm = Actor.getEquipment(actor, Actor.EQUIPMENT_SLOT.Helmet)
    if helm and helm:isValid() and Armor.objectIsInstance(helm) then
        local hRec = Armor.record(helm)
        local hWt = (hRec and hRec.weight) or 0
        addHz = addHz + ((hWt >= 4.0) and 1.8 or 1.0)
    end

    local shield = Actor.getEquipment(actor, Actor.EQUIPMENT_SLOT.CarriedLeft)
    if shield and shield:isValid() and Armor.objectIsInstance(shield) then
        local sRec = Armor.record(shield)
        if sRec and sRec.type == Armor.TYPE.Shield then
            local sId = string.lower(tostring(shield.recordId or ''))
            local sWt = sRec.weight or 10.0
            local shZ = 28.0
            if shield.getBoundingBox then
                local okSb, sBox = pcall(function() return shield:getBoundingBox() end)
                if okSb and sBox and sBox.halfSize and sBox.halfSize.z > 2.0 then
                    shZ = sBox.halfSize.z
                end
            end
            local isTower = (string.find(sId, 'tower', 1, true) ~= nil) or (shZ >= 36.0) or (sWt >= 16.0)
            local isBuckler = (not isTower) and ((string.find(sId, 'buckler', 1, true) ~= nil) or (sWt <= 6.0))
            local drawnMult = (Actor.getStance(actor) == Actor.STANCE.Weapon) and 1.0 or 0.45
            local shAdd = (isTower and 3.5 or (isBuckler and 1.2 or 2.2)) * drawnMult
            addHoriz = addHoriz + shAdd
            if isTower and drawnMult > 0.8 then addHz = addHz + 1.0 end
        end
    end

    pm_equipBoxCache[actor.id] = { t = nowEq, addHoriz = addHoriz, addHz = addHz }
    return hx + addHoriz, hy + addHoriz, hz + addHz
end


local function pm_getActorCapsuleRig(actor)
    local ap = actor.position
    local yaw = actor.rotation:getYaw()
    local fwd = util.vector3(math.sin(yaw), math.cos(yaw), 0)
    local right = util.vector3(math.cos(yaw), -math.sin(yaw), 0)
    local s = math.max(0.1, actor.scale or 1.0)
    local recId = string.lower(tostring(actor.recordId or ''))

    local okB, bbox = pcall(function() return actor:getBoundingBox() end)
    local hasValidBox = (okB and bbox and bbox.halfSize and bbox.halfSize.x > 0.5 and bbox.halfSize.x < 5000.0 and bbox.halfSize.z > 0.5 and bbox.halfSize.z < 5000.0)
    local rawHx = hasValidBox and bbox.halfSize.x or (18.0 * s)
    local rawHy = hasValidBox and bbox.halfSize.y or (18.0 * s)
    local rawHz = hasValidBox and bbox.halfSize.z or (62.0 * s)
    local ctr = (hasValidBox and bbox.center) or (ap + util.vector3(0, 0, rawHz))

    -- 1. Humanoid NPCs: Tight Head Sphere + Chest Torso + Pelvis/Legs + Arm Capsules
    if types.NPC.objectIsInstance(actor) then
        local hx, hy, hz = pm_resolveExactEntityBounds(actor, rawHx, rawHy, rawHz)
        local fullH = math.max(48.0, hz * 2.0)
        local chestR = math.max(7.5, math.min(16.0, math.min(hx, hy) * 0.78))
        local headR  = math.max(5.5, math.min(9.0, chestR * 0.68))
        local legR   = math.max(7.0, chestR * 0.88)
        local armR   = math.max(4.0, chestR * 0.42)
        local parts = {
            { zone = 'head',  p0 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.80), p1 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.96), r = headR },
            { zone = 'torso', p0 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.48), p1 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.76), r = chestR },
            { zone = 'legs',  p0 = util.vector3(ap.x, ap.y, ap.z + 4.0),          p1 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.46), r = legR },
            { zone = 'arm',   p0 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.50) - right * (chestR + 2.0), p1 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.72) - right * (chestR + 1.5), r = armR },
            { zone = 'arm',   p0 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.50) + right * (chestR + 2.0), p1 = util.vector3(ap.x, ap.y, ap.z + fullH * 0.72) + right * (chestR + 1.5), r = armR },
        }
        return parts
    end

    -- 2. Betty / Bull Netch: Floating Dome Bell + Narrow Upper Tentacle Core (zero tentacle air bloat)
    if string.find(recId, 'netch', 1, true) then
        local domeR = math.min(44.0, math.max(26.0, rawHx * 0.30))
        local domeZ = ctr.z + (rawHz * 0.62)
        return {
            { zone = 'head',  p0 = util.vector3(ctr.x, ctr.y, domeZ - domeR * 0.35), p1 = util.vector3(ctr.x, ctr.y, domeZ + domeR * 0.55), r = domeR },
            { zone = 'torso', p0 = util.vector3(ctr.x, ctr.y, ctr.z + rawHz * 0.05), p1 = util.vector3(ctr.x, ctr.y, domeZ - domeR * 0.25), r = domeR * 0.34 },
        }
    end

    -- 3. Cliff Racer: Head/Beak + Chest/Torso + Tapered Tail Spine (zero wingtip bloat)
    if string.find(recId, 'racer', 1, true) then
        local cPos = util.vector3(ctr.x, ctr.y, ctr.z)
        return {
            { zone = 'head',  p0 = cPos + fwd * (22.0 * s) + util.vector3(0, 0, 12.0 * s), p1 = cPos + fwd * (36.0 * s) + util.vector3(0, 0, 18.0 * s), r = 9.5 * s },
            { zone = 'torso', p0 = cPos - fwd * (8.0 * s),                                p1 = cPos + fwd * (20.0 * s) + util.vector3(0, 0, 8.0 * s),  r = 14.5 * s },
            { zone = 'legs',  p0 = cPos - fwd * (42.0 * s) - util.vector3(0, 0, 14.0 * s), p1 = cPos - fwd * (10.0 * s),                               r = 7.0 * s },
        }
    end

    -- 4. Guar / Alit / Kagouti: Snout/Head + Ribcage + Pelvis + Tapered Tail (tightly follows spine!)
    if string.find(recId, 'guar', 1, true) or string.find(recId, 'alit', 1, true) or string.find(recId, 'kagouti', 1, true) then
        local isGuar = string.find(recId, 'guar', 1, true) ~= nil
        local g = isGuar and 1.0 or 0.85
        return {
            { zone = 'head',  p0 = ap + fwd * (56.0 * g * s) + util.vector3(0, 0, 56.0 * g * s), p1 = ap + fwd * (84.0 * g * s) + util.vector3(0, 0, 62.0 * g * s), r = 16.0 * g * s },
            { zone = 'torso', p0 = ap + fwd * (18.0 * g * s) + util.vector3(0, 0, 46.0 * g * s), p1 = ap + fwd * (54.0 * g * s) + util.vector3(0, 0, 54.0 * g * s), r = 21.0 * g * s },
            { zone = 'legs',  p0 = ap - fwd * (10.0 * g * s) + util.vector3(0, 0, 34.0 * g * s), p1 = ap + fwd * (14.0 * g * s) + util.vector3(0, 0, 42.0 * g * s), r = 15.5 * g * s },
        }
    end

    -- 5. Nix-Hound / Rat: Low Spine Snout + Torso + Rear
    if string.find(recId, 'hound', 1, true) or string.find(recId, 'rat', 1, true) then
        local rScale = string.find(recId, 'rat', 1, true) and 0.55 or 1.0
        return {
            { zone = 'head',  p0 = ap + fwd * (24.0 * rScale * s) + util.vector3(0, 0, 24.0 * rScale * s), p1 = ap + fwd * (42.0 * rScale * s) + util.vector3(0, 0, 26.0 * rScale * s), r = 10.5 * rScale * s },
            { zone = 'torso', p0 = ap - fwd * (18.0 * rScale * s) + util.vector3(0, 0, 22.0 * rScale * s), p1 = ap + fwd * (22.0 * rScale * s) + util.vector3(0, 0, 24.0 * rScale * s), r = 14.0 * rScale * s },
        }
    end

    -- 5b. Quadrupeds, Bears, Wolves, Boars, Durzogs, Kwama, Horkers & Shalk: Horizontal Spine Rig
    if string.find(recId, 'wolf', 1, true) or string.find(recId, 'bear', 1, true) or string.find(recId, 'boar', 1, true)
       or string.find(recId, 'durzog', 1, true) or string.find(recId, 'horker', 1, true) or string.find(recId, 'kwama', 1, true)
       or string.find(recId, 'shalk', 1, true) or string.find(recId, 'slaughterfish', 1, true) or string.find(recId, 'dreugh', 1, true)
       or string.find(recId, 'sabre', 1, true) or string.find(recId, 'horse', 1, true) or string.find(recId, 'stag', 1, true)
       or string.find(recId, 'deer', 1, true) or string.find(recId, 'troll', 1, true) == false and (string.find(recId, '_fau_', 1, true) ~= nil) then
        local hxB, hyB, hzB = pm_resolveExactEntityBounds(actor, rawHx, rawHy, rawHz)
        local spineHalf = math.max(18.0 * s, math.min(68.0 * s, math.max(hxB, hyB) * 0.82))
        local bodyR     = math.max(11.0 * s, math.min(28.0 * s, math.min(hxB, hyB) * 0.72))
        local midZ      = math.max(14.0 * s, math.min(54.0 * s, hzB * 0.78))
        return {
            { zone = 'head',  p0 = ap + fwd * (spineHalf * 0.55) + util.vector3(0, 0, midZ * 1.05), p1 = ap + fwd * (spineHalf * 1.05) + util.vector3(0, 0, midZ * 1.12), r = bodyR * 0.72 },
            { zone = 'torso', p0 = ap - fwd * (spineHalf * 0.35) + util.vector3(0, 0, midZ),        p1 = ap + fwd * (spineHalf * 0.50) + util.vector3(0, 0, midZ * 1.02), r = bodyR },
            { zone = 'legs',  p0 = ap - fwd * (spineHalf * 0.90) + util.vector3(0, 0, midZ * 0.85), p1 = ap - fwd * (spineHalf * 0.35) + util.vector3(0, 0, midZ * 0.95), r = bodyR * 0.82 },
        }
    end

    -- 5b. Quadrupeds, Bears, Wolves, Boars, Durzogs, Kwama, Horkers & Shalk: Horizontal Spine Rig
    if string.find(recId, 'wolf', 1, true) or string.find(recId, 'bear', 1, true) or string.find(recId, 'boar', 1, true)
       or string.find(recId, 'durzog', 1, true) or string.find(recId, 'horker', 1, true) or string.find(recId, 'kwama', 1, true)
       or string.find(recId, 'shalk', 1, true) or string.find(recId, 'slaughterfish', 1, true) or string.find(recId, 'dreugh', 1, true)
       or string.find(recId, 'sabre', 1, true) or string.find(recId, 'horse', 1, true) or string.find(recId, 'stag', 1, true)
       or string.find(recId, 'deer', 1, true) or (string.find(recId, 'troll', 1, true) == nil and string.find(recId, '_fau_', 1, true) ~= nil) then
        local hxB, hyB, hzB = pm_resolveExactEntityBounds(actor, rawHx, rawHy, rawHz)
        local spineHalf = math.max(18.0 * s, math.min(68.0 * s, math.max(hxB, hyB) * 0.82))
        local bodyR     = math.max(11.0 * s, math.min(28.0 * s, math.min(hxB, hyB) * 0.72))
        local midZ      = math.max(14.0 * s, math.min(54.0 * s, hzB * 0.78))
        return {
            { zone = 'head',  p0 = ap + fwd * (spineHalf * 0.55) + util.vector3(0, 0, midZ * 1.05), p1 = ap + fwd * (spineHalf * 1.05) + util.vector3(0, 0, midZ * 1.12), r = bodyR * 0.72 },
            { zone = 'torso', p0 = ap - fwd * (spineHalf * 0.35) + util.vector3(0, 0, midZ),        p1 = ap + fwd * (spineHalf * 0.50) + util.vector3(0, 0, midZ * 1.02), r = bodyR },
            { zone = 'legs',  p0 = ap - fwd * (spineHalf * 0.90) + util.vector3(0, 0, midZ * 0.85), p1 = ap - fwd * (spineHalf * 0.35) + util.vector3(0, 0, midZ * 0.95), r = bodyR * 0.82 },
        }
    end

    -- 6. Centurion Spider / Mudcrab / Scrib: Compact Central Carapace/Chassis Only
    if string.find(recId, 'spider', 1, true) or string.find(recId, 'crab', 1, true) or string.find(recId, 'scrib', 1, true) then
        local isSpider = string.find(recId, 'spider', 1, true) ~= nil
        local rBody = (isSpider and 18.0 or 14.5) * s
        local hTop  = (isSpider and 34.0 or 18.0) * s
        return {
            { zone = 'torso', p0 = ap + util.vector3(0, 0, 4.0 * s), p1 = ap + util.vector3(0, 0, hTop), r = rBody },
        }
    end

    -- 7. Humanoid & Bipedal Creatures (Dremora, Golden Saint, Skeleton, Lich, Draugr, Ash Creatures, Werewolf, Troll, Ogrim, Giant, Spriggan, Goblin, Riekling, Centurion, Atronach)
    local hx, hy, hz = pm_resolveExactEntityBounds(actor, rawHx, rawHy, rawHz)
    local fullH = math.max(32.0, hz * 2.0)
    local isAtronach = string.find(recId, 'atronach', 1, true) ~= nil
    local coreR = isAtronach and (13.5 * s) or math.max(7.0, math.min(34.0, math.min(hx, hy) * 0.85))
    local armR = math.max(4.0, coreR * 0.44)
    return {
        { zone = 'head',  p0 = ap + util.vector3(0, 0, fullH * 0.78), p1 = ap + util.vector3(0, 0, fullH * 0.96), r = coreR * 0.72 },
        { zone = 'torso', p0 = ap + util.vector3(0, 0, fullH * 0.44), p1 = ap + util.vector3(0, 0, fullH * 0.76), r = coreR },
        { zone = 'legs',  p0 = ap + util.vector3(0, 0, 4.0),          p1 = ap + util.vector3(0, 0, fullH * 0.42), r = coreR * 0.88 },
        { zone = 'arm',   p0 = ap + util.vector3(0, 0, fullH * 0.48) - right * (coreR + 2.0), p1 = ap + util.vector3(0, 0, fullH * 0.72) - right * (coreR + 1.5), r = armR },
        { zone = 'arm',   p0 = ap + util.vector3(0, 0, fullH * 0.48) + right * (coreR + 2.0), p1 = ap + util.vector3(0, 0, fullH * 0.72) + right * (coreR + 1.5), r = armR },
    }
end

local function pm_intersectRayCapsule(rayOrig, rayDir, maxDist, cap)
    local u = rayDir
    local v = cap.p1 - cap.p0
    local w = rayOrig - cap.p0
    local a = u:dot(u)
    local b = u:dot(v)
    local c = v:dot(v)
    local d = u:dot(w)
    local e = v:dot(w)
    local denom = a * c - b * b
    local sc, tc
    if denom < 1e-6 then
        sc = 0.0
        tc = (b > c) and (d / b) or (e / c)
    else
        sc = (b * e - c * d) / denom
        tc = (a * e - b * d) / denom
    end
    sc = math.max(0.0, math.min(maxDist, sc))
    tc = math.max(0.0, math.min(1.0, tc))
    local pRay = rayOrig + (u * sc)
    local pSeg = cap.p0 + (v * tc)
    local dist = (pRay - pSeg):length()
    return dist, sc, pRay, pSeg
end

local function pm_getCrosshairRay3D()
    local origin = nil
    local dir = nil
    if camera and camera.getPosition and camera.viewportToWorldVector then
        local okP, camPos = pcall(camera.getPosition)
        local okV, camVec = pcall(camera.viewportToWorldVector, util.vector2(0.5, 0.5))
        if okP and camPos and okV and camVec and camVec:length() > 0.001 then
            origin = camPos
            dir = camVec:normalize()
        end
    end
    if not origin or not dir then
        local selfScale = math.max(0.5, self.scale or 1.0)
        local yaw = self.rotation:getYaw()
        local pitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0
        local cp = math.cos(pitch)
        origin = self.position + util.vector3(0, 0, 114.0 * selfScale)
        dir = util.vector3(math.sin(yaw) * cp, math.cos(yaw) * cp, -math.sin(pitch)):normalize()
    end
    return origin, dir
end

local function pm_evalActor3DHitbox(actor, myPos, maxRange, aimPitch)
    if (not types.NPC.objectIsInstance(actor) and not types.Creature.objectIsInstance(actor)) or Actor.isDead(actor) then
        return nil
    end
    local actPos = actor.position
    local dx = actPos.x - myPos.x
    local dy = actPos.y - myPos.y
    local coarseDz = actPos.z - myPos.z
    local reachPad = maxRange + 60.0
    -- Fast early reject before C++ bounding-box or raycast calls
    if math.abs(dx) > reachPad or math.abs(dy) > reachPad or math.abs(coarseDz) > (maxRange + 150.0) then
        return nil
    end

    local centerDist = math.sqrt((dx * dx) + (dy * dy))
    if centerDist <= 0.001 then return nil end

    -- Cache bounding-box extents per actor per swing to eliminate repeated C++ bridge calls
    local hx, hy, hz
    local cachedBox = activeSwing and activeSwing.bboxCache and activeSwing.bboxCache[actor.id]
    if cachedBox then
        hx, hy, hz = cachedBox[1], cachedBox[2], cachedBox[3]
    else
        local s = math.max(0.1, actor.scale or 1.0)
        local okB, bbox = pcall(function() return actor:getBoundingBox() end)
        hx = (okB and bbox and bbox.halfSize and bbox.halfSize.x > 0) and bbox.halfSize.x or (18.0 * s)
        hy = (okB and bbox and bbox.halfSize and bbox.halfSize.y > 0) and bbox.halfSize.y or (18.0 * s)
        hz = (okB and bbox and bbox.halfSize and bbox.halfSize.z > 0) and bbox.halfSize.z or (62.0 * s)
        hx, hy, hz = pm_resolveExactEntityBounds(actor, hx, hy, hz)
        hx, hy, hz = pm_getEquipmentHitboxExpansion(actor, hx, hy, hz)
        if activeSwing then
            activeSwing.bboxCache = activeSwing.bboxCache or {}
            activeSwing.bboxCache[actor.id] = { hx, hy, hz }
        end
    end

    local fullHeight = hz * 2.0
    local eyeOrigin, aimDir3D = pm_getCrosshairRay3D()
    local camOffset = (eyeOrigin - myPos):length()
    local maxRayReach = maxRange + camOffset

    local tFat = Actor.stats and Actor.stats.dynamic and Actor.stats.dynamic.fatigue(actor)
    local isKnockedDown = (tFat ~= nil and (tFat.current or 1) <= 0)
    local rig = pm_getActorCapsuleRig(actor)
    if isKnockedDown then
        rig = {
            { zone = 'torso', p0 = actPos + util.vector3(-34.0, -34.0, 14.0), p1 = actPos + util.vector3(34.0, 34.0, 14.0), r = 34.0 }, { zone = 'torso', p0 = actPos + util.vector3(-34.0, 34.0, 14.0), p1 = actPos + util.vector3(34.0, -34.0, 14.0), r = 34.0 }
        }
    end

    local worldUp = util.vector3(0, 0, 1)
    local right3D = aimDir3D:cross(worldUp)
    if right3D:length() > 0.001 then right3D = right3D:normalize() else right3D = util.vector3(1, 0, 0) end
    local up3D = right3D:cross(aimDir3D):normalize()

    local atkType = activeSwing and activeSwing.attackType or 'slash'
    local isCleaveTarget = activeSwing and activeSwing.hasFirstTarget
    local sideIn = (self.controls and self.controls.sideMovement) or 0
    local camRoll = (camera and camera.getRoll and camera.getRoll()) or 0
    local tiltAngle = (atkType == 'chop') and 1.5708
        or ((atkType == 'thrust') and 0.0
        or (camRoll + (sideIn * 0.66)))

    local sweepAxis = (right3D * math.cos(tiltAngle) + up3D * math.sin(tiltAngle)):normalize()
    local fanAngles = (atkType == 'thrust') and { 0.0 }
        or ((atkType == 'chop') and { -0.18, -0.09, 0.0, 0.09, 0.18 }
        or { -0.28, -0.14, 0.0, 0.14, 0.28 })

    local rayPad = isCleaveTarget and 7.0
        or ((atkType == 'thrust') and 0.0
        or ((atkType == 'chop') and 3.5
        or 5.0))

    local bestPerp, bestExactHit, bestClampedZ = 99999, nil, nil
    for _, ang in ipairs(fanAngles) do
        local rayDir = (aimDir3D * math.cos(ang) + sweepAxis * math.sin(ang)):normalize()
        for _, cap in ipairs(rig) do
            local pDist, sc, pRay, pSeg = pm_intersectRayCapsule(eyeOrigin, rayDir, maxRayReach, cap)
            if pDist <= (cap.r + rayPad) and pDist < bestPerp then
                bestPerp = pDist
                bestClampedZ = pSeg.z
                bestExactHit = pRay
            end
        end
    end

    if not bestExactHit then
        return nil
    end
    local clampedHitZ = bestClampedZ
    local exactHitPos = bestExactHit
    local dzReach = (clampedHitZ - (myPos.z + 114.0)) * (isKnockedDown and 0.35 or 1.0)
    local dist3D = math.sqrt((dx * dx) + (dy * dy) + (dzReach * dzReach))
    local bodyRadius = math.max(hx or 18.0, hy or 18.0)
    local surfaceDist = math.max(1.0, dist3D - bodyRadius)
    if surfaceDist > maxRange then return nil end

    -- Cached world-geometry line-of-sight check to exact 3D impact point
    local losOk = true
    if activeSwing then
        activeSwing.losCache = activeSwing.losCache or {}
        local cached = activeSwing.losCache[actor.id]
        if cached ~= nil then
            losOk = cached
        else
            pm_rayIgnoreList = pm_rayIgnoreList or { self, nil }
            pm_rayIgnoreList[1] = self
            pm_rayIgnoreList[2] = actor
            local okRay, ray = pcall(nearby.castRay, eyeOrigin, exactHitPos, { ignore = pm_rayIgnoreList })
    local isFloorHit = (ray and ray.hitNormal and ray.hitNormal.z > 0.60)
    if okRay and ray and ray.hit and (not isFloorHit) and pm_isSolidObstacle(ray.hitObject) then
                losOk = false
            end
            activeSwing.losCache[actor.id] = losOk
        end
    end
    if not losOk then
        return nil
    end

    return surfaceDist, dx, dy, exactHitPos
end
local function pm_checkWallStrike(swing)
    if not getSetting('wallClankRecoil', true) then return false end
    if not swing or swing.wallChecked then return false end
    swing.wallChecked = true
    local yaw = self.rotation:getYaw()
    local pitch = self.rotation:getPitch()
    local cp = math.cos(pitch)
    local dir = util.vector3(math.sin(yaw) * cp, math.cos(yaw) * cp, -math.sin(pitch))
    local eye = self.position + util.vector3(0, 0, 108)
    local reach = math.min(165, (swing.maxRange or BASE_REACH) * 0.82)
    local okRay, ray = pcall(nearby.castRay, eye, eye + (dir * reach), { ignore = self })
    local isFloorHit = (ray and ray.hitNormal and ray.hitNormal.z > 0.60)
    if okRay and ray and ray.hit and (not isFloorHit) and pm_isSolidObstacle(ray.hitObject) then
        local pitchNow = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0
        local isVerticalChop = (math.abs(pitchNow) >= 0.30)
        local isThrust = (swing.attackType == 'thrust')
        if not isVerticalChop and not isThrust then
            if ray.hitPos then
                pm_sendKineticFX(ray.hitPos, 'shield_skim', false)
            end
            pcall(ambient.playSound, 'Heavy Armor Hit', { volume = 0.72, pitch = 1.38 })
            pm_nativeRumble(0.45, 0.55, 75)
            local fatW = Actor.stats.dynamic.fatigue(self)
            if fatW then fatW.current = math.max(0, fatW.current - 5) end
            pm_stingTimer = 0.14; pm_stingDuration = 0.14
            pm_stingPitch = -0.016
            pm_stingRoll = 0.020
        end
        return (not isVerticalChop and not isThrust)
    end
    return false
end
local pm_lastNativeCleaveTime = -100
local function finishSwing()
    if activeSwing and not activeSwing.hasFirstTarget then pm_momentumStacks = 0 end
    if not activeSwing then return end
    if not activeSwing.hasFirstTarget and pm_checkWallStrike(activeSwing) then
        activeSwing.wallHit = true
        activeSwing.blocked = true
    end
    local w = activeSwing.weapon
    local hadRecentNativeHit = (core.getSimulationTime() - (pm_lastNativeCleaveTime or -100)) < 0.55
    if activeSwing.wallHit then
        pm_triggerHandSting(w, true)
    elseif not activeSwing.hasFirstTarget and not activeSwing.blocked and not hadRecentNativeHit then
        if getSetting('heavyWhiffPenalty', true) and isTwoHandedMeleeWeapon(w) and (activeSwing.charge or 0.5) >= 0.55 and (activeSwing.charge or 0.5) < 0.98 then
            pm_triggerHandSting(w, false)
            local wf = getWeightFactor(w)
            local penalty = (0.16 + wf * 0.20) * getHeavyWeaponSwingMult(w) * getAttributeRecoveryMult()
            lastSwingStartTime = lastSwingStartTime + penalty
        end
    else
        local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(w)
        if activeSwing.extraHits > 0 or activeSwing.blocked then
            local totalDrag = activeSwing.extraHits + (activeSwing.blocked and 1 or 0)
            local fatigue = Actor.stats.dynamic.fatigue(self)
            fatigue.current = math.max(0, fatigue.current - (totalDrag * fatiguePerHit))
            core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
                player = self,
                extraHits = totalDrag,
                slowPerStack = slowPerStack,
            })
        end
    end
    activeSwing = nil
end

local function onCleaveTrigger(data)
    if not getSetting('enabled', true) then return end

    local now = core.getSimulationTime()
    local weapon = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if isSingleTargetDragWeapon(weapon) then
        lastSwingStartTime = now
        activeSwing = nil
        pendingRelease = nil
        return
    end
    if not isTwoHandedMeleeWeapon(weapon) and not pm_isOneHandCleaveWeapon(weapon) then return end

    if isStaffWeapon(weapon) and lastChargeDuration < 1.0 then
        if onShieldBlocked then onShieldBlocked() end
        return
    end
    local dmg = data.rawDamage or 0
    if dmg <= 0 then return end

    pm_lastNativeCleaveTime = now
    pendingRelease = nil
    activeProjectile = nil
    local window = getSetting('swingWindow', 0.40)

    if activeSwing and activeSwing.isWhiffStart and now < activeSwing.endTime then
        activeSwing.isWhiffStart = false
        activeSwing.hasFirstTarget = true
        activeSwing.currentDamage = dmg
        activeSwing.hitIds[data.primaryTargetId] = true
        return
    end

    if pm_isOneHandCleaveWeapon(weapon) then
        local cooldown1H = getSetting('swingCooldown', 1.0) * getWeaponCooldownMult(weapon) * 1.35 * (pm_fatigueSprintLocked and 1.15 or 1.0)
        if (now - lastSwingStartTime) < cooldown1H then
            return
        end
        lastSwingStartTime = now
        local maxRange1H = math.max(getSetting('oneHandCleaveRange', PM_1H_CLEAVE_RANGE), getReach(weapon) * 0.88)
        local offhandItem = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedLeft)
        local shieldPenalty = (offhandItem and offhandItem:isValid() and types.Armor.objectIsInstance(offhandItem)) and 0.75 or 1.0
        local carryFrac  = (getSetting('oneHandCleaveCarryPct', 38) / 100.0) * shieldPenalty
        local cleaveDmg  = math.max(MIN_DAMAGE, math.floor(dmg * carryFrac + 0.5))
        local yaw1H      = self.rotation:getYaw()
        local pitch1H    = self.rotation:getPitch()
        local fwdX       = math.sin(yaw1H)
        local fwdY       = math.cos(yaw1H)
        local bestTarget = nil
        local bestDist   = maxRange1H + 1

        for _, actor in ipairs(nearby.actors) do
            if actor:isValid() and actor.id ~= self.id and actor.id ~= data.primaryTargetId and not pm_isProtectedAllyInCombat(actor) then
                local isAlive = true
                local okDead, deadVal = pcall(function() return Actor.isDead(actor) end)
                if okDead and deadVal then isAlive = false end
                if isAlive then
                    local dist, dx, dy = pm_evalActor3DHitbox(actor, self.position, maxRange1H, pitch1H)
                    if dist and dist < bestDist then
                        local cDist = math.sqrt(dx * dx + dy * dy)
                        local dot = (cDist > 0) and ((dx * fwdX + dy * fwdY) / cDist) or 0
                        if dot >= 0.68 then
                            bestDist = dist
                            bestTarget = actor
                        end
                    end
                end
            end
        end

        if bestTarget then
            if (cleaveDmg or 0) >= 18 then pm_nativeShockwave(yaw1H, 720, 140) end
            pm_nativeRumble(math.min(1.0, 0.25 + (cleaveDmg or 10)/70.0), math.min(1.0, 0.35 + (cleaveDmg or 10)/60.0), 110); bestTarget:sendEvent('WeaponCleave_TakeHit', {
                attacker = self,
                weapon = weapon,
                damage = math.max(1, math.floor(cleaveDmg * pm_getNativeFlickMult() + 0.5)),
                nonLethal = getSetting('nonLethalSecondary', true),
            })
            local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(weapon)
            local fatigue = Actor.stats.dynamic.fatigue(self)
            fatigue.current = math.max(0, fatigue.current - fatiguePerHit)
            core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
                player = self,
                extraHits = 1,
                slowPerStack = slowPerStack,
            })
        end
        return
    end
    local cooldown = getSetting('swingCooldown', 1.0) * getWeaponCooldownMult(weapon) * (pm_fatigueSprintLocked and 1.15 or 1.0)
    if (now - lastSwingStartTime) < cooldown then
        return
    end

    lastSwingStartTime = now
    activeSwing = {
                startTime = now,
        endTime = now + window,
        weapon = weapon,
        currentDamage = math.max(1, math.floor(dmg * pm_getNativeFlickMult() + 0.5)),
        decayRate = pm_isOneHandCleaveWeapon(weapon) and 0.45 or getEffectiveDecay(weapon),
        maxRange = pm_isOneHandCleaveWeapon(weapon) and math.max(getSetting('oneHandCleaveRange', PM_1H_CLEAVE_RANGE), getReach(weapon) * 0.88) or getReach(weapon),
        prevYaw = self.rotation:getYaw(),
                totalYawDrag = 0.0,
                dragSign = 0,
        extraHits = 0,
        hasFirstTarget = true,
        blocked = false,
        hitIds = {
            [self.id] = true,
            [data.primaryTargetId] = true,
        },
    }
end

onShieldBlocked = function()
    if not getSetting('enabled', true) then return end
    if not getSetting('shieldStopsCleave', true) then return end

    local weapon = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not isDragEligibleWeapon(weapon) and not activeSwing then return end

    pendingRelease = nil
    if activeSwing then
        activeSwing.blocked = true
        finishSwing()
    else
        local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(weapon)
        local fatigue = Actor.stats.dynamic.fatigue(self)
        fatigue.current = math.max(0, fatigue.current - fatiguePerHit)
        core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
            player = self,
            extraHits = 1,
            slowPerStack = slowPerStack,
        })
    end
end

local pm_lastSlipScan = 0
local function pm_updateSlipAndEnemySwings(now)
    if (now - pm_lastSlipScan) < 0.065 then return end
    pm_lastSlipScan = now
    if not getBeta('enableSlipCounter1H', true) and not getBeta('enableBladeClash', true) then return end
    local w = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    local is1H = pm_isOneHandCleaveWeapon(w)
    local strafing = math.abs((self.controls and self.controls.sideMovement) or 0) > 0.25

    local function safeIsPlaying(a, g) local ok, res = pcall(animation.isPlaying, a, g); return ok and res end
    local myPosSlip = self.position
    local mx, my, mz = myPosSlip.x, myPosSlip.y, myPosSlip.z
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act:isValid() and not Actor.isDead(act) then
            local ap = act.position
            local adx, ady, adz = ap.x - mx, ap.y - my, ap.z - mz
            if math.abs(adx) <= 170 and math.abs(ady) <= 170 and math.abs(adz) <= 170 then
                local dist = math.sqrt((adx * adx) + (ady * ady) + (adz * adz))
                if dist <= 165 then

                local attacking = safeIsPlaying(act, 'weapononehand')
                    or safeIsPlaying(act, 'weapontwohand')
                    or safeIsPlaying(act, 'weapontwowide')
                    or safeIsPlaying(act, 'handtohand')
                if attacking then
                    if not pm_enemySwingTracker[act.id] then
                        pm_enemySwingTracker[act.id] = now
                    end
                    if is1H and strafing and dist <= 135 and now >= pm_slipCooldownUntil and getBeta('enableSlipCounter1H', true) then
                        pm_slipCounterUntil = now + 1.15
                        pm_slipCooldownUntil = now + 2.40
                        pm_sendKineticFX(self.position + util.vector3(0, 0, 90), 'slip_counter', false)
                    end
                else
                    pm_enemySwingTracker[act.id] = nil
                end
                else
                    pm_enemySwingTracker[act.id] = nil
                end
            else
                pm_enemySwingTracker[act.id] = nil
            end
        end
    end
end

local pm_lastBurdenPulse = 0
local function pm_updateDrawnWeaponSpeed(now)
    if (now - pm_lastBurdenPulse) < 1.1 then return end
    pm_lastBurdenPulse = now
    if genSettings:get('masterModEnabled') == false or (pm_compat and pm_compat.externalSpeed) or not getBeta('enableHandleStrikes', true) then pm_clearWeaponBurden(); return end
    if Actor.getStance(self) ~= Actor.STANCE.Weapon then pm_clearWeaponBurden(); return end
    local w = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not w or not w:isValid() or not Weapon.objectIsInstance(w) then pm_clearWeaponBurden(); return end
    local wt = Weapon.record(w).weight or 0
    if wt >= 18 then
        local slow = math.min(15, math.max(4, math.floor((wt - 14) * 0.45)))
        if pm_appliedBurdenAmt ~= slow then
            pm_clearWeaponBurden()
            local spd = Actor.stats and Actor.stats.attributes and Actor.stats.attributes.speed(self)
            if spd then
                spd.modifier = (spd.modifier or 0) - slow
                pm_appliedBurdenAmt = slow
            end
        end
    else
        pm_clearWeaponBurden()
    end
end

local pm_devModeState = 0 -- 0=OFF, 1=Coords+3D Fan, 2=Live 3D Box+Weakpoint Rings, 3=Combat Reset
local pm_wasF8Pressed = false
local pm_devStats = { hits = 0, heads = 0, tips = 0, sumDist = 0, maxDmg = 0 }

local function pm_isDevHitCoordsEnabled()
    if pm_devModeState > 0 then return true end
    return getBeta('enableDevHitCoords', false)
end

local function pm_drawTarget3DBoxAndZones(targetAct, bHx, bHy, bHz, announce)
    if not targetAct or not targetAct:isValid() then return end
    local rig = pm_getActorCapsuleRig(targetAct)
    local glowPts = {}
    for _, cap in ipairs(rig) do
        local seg = cap.p1 - cap.p0
        local segLen = seg:length()
        local steps = math.max(1, math.min(4, math.floor(segLen / math.max(8.0, cap.r * 1.1)) + 1))
        local auraScale = math.max(0.14, math.min(1.45, cap.r / 30.0))
        for st = 0, steps do
            local t = (steps == 0) and 0.5 or (st / steps)
            local pt = cap.p0 + (seg * t)
            table.insert(glowPts, { pos = pt, zone = 'shell', scale = auraScale })
        end
        if cap.zone == 'head' then
            table.insert(glowPts, { pos = (cap.p0 + cap.p1) * 0.5, zone = 'head', scale = auraScale * 0.95 })
        end
    end
    core.sendGlobalEvent('PM_DevEnchantGlow', { pts = glowPts })
    if announce then
        ui.showMessage(string.format("[DEV CAPSULE RIG] %s | %d tight body capsules active", tostring(targetAct.recordId or "actor"), #rig))
    end
end

local pm_lastDevReticleScan = 0
local function pm_updateDevReticleScanner(now)
    if not pm_isDevHitCoordsEnabled() then return end
    if (now - pm_lastDevReticleScan) < 0.45 then return end
    pm_lastDevReticleScan = now
    local eyeOrigin, aimDir3D = pm_getCrosshairRay3D()
    local bestAct, bestD, bestZPct, bestZone, bHx, bHy, bHz = nil, 9999, 0, "?", 18, 18, 62
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act:isValid() and not Actor.isDead(act) then
            local ap = act.position
            local tx, ty = ap.x - eyeOrigin.x, ap.y - eyeOrigin.y
            local horizD = math.sqrt(tx * tx + ty * ty)
            if horizD > 1.0 and horizD <= 340.0 then
                local s = math.max(0.1, act.scale or 1.0)
                local okB, bbox = pcall(function() return act:getBoundingBox() end)
                local hx = (okB and bbox and bbox.halfSize and bbox.halfSize.x > 0) and bbox.halfSize.x or (18.0 * s)
                local hy = (okB and bbox and bbox.halfSize and bbox.halfSize.y > 0) and bbox.halfSize.y or (18.0 * s)
                local hz = (okB and bbox and bbox.halfSize and bbox.halfSize.z > 0) and bbox.halfSize.z or (62.0 * s)
                hx, hy, hz = pm_resolveExactEntityBounds(act, hx, hy, hz)
                hx, hy, hz = pm_getEquipmentHitboxExpansion(act, hx, hy, hz)
                local fullH = hz * 2.0
                local rigScan = pm_getActorCapsuleRig(act)
                local rMinX, rMinY, rMinZ, rMaxX, rMaxY, rMaxZ, rMaxRad = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9, 8.0
                for _, cap in ipairs(rigScan) do
                    if cap.r > rMaxRad then rMaxRad = cap.r end
                    rMinX = math.min(rMinX, cap.p0.x - cap.r, cap.p1.x - cap.r); rMaxX = math.max(rMaxX, cap.p0.x + cap.r, cap.p1.x + cap.r)
                    rMinY = math.min(rMinY, cap.p0.y - cap.r, cap.p1.y - cap.r); rMaxY = math.max(rMaxY, cap.p0.y + cap.r, cap.p1.y + cap.r)
                    rMinZ = math.min(rMinZ, cap.p0.z - cap.r, cap.p1.z - cap.r); rMaxZ = math.max(rMaxZ, cap.p0.z + cap.r, cap.p1.z + cap.r)
                end
                local obbScan = { center = util.vector3((rMinX + rMaxX)*0.5, (rMinY + rMaxY)*0.5, (rMinZ + rMaxZ)*0.5), halfW = rMaxRad, halfL = rMaxRad, botZ = rMinZ, topZ = rMaxZ }
                local sxT, syT, szT = obbScan.center.x - eyeOrigin.x, obbScan.center.y - eyeOrigin.y, obbScan.center.z - eyeOrigin.z
                local proj = math.max(0.0, sxT * aimDir3D.x + syT * aimDir3D.y + szT * aimDir3D.z)
                local pt = eyeOrigin + (aimDir3D * proj)
                local rad = math.max(hx, hy) + 3.0
                local radObb = math.max(obbScan.halfW, obbScan.halfL) + 6.0
                if ((pt.x - obbScan.center.x)^2 + (pt.y - obbScan.center.y)^2) <= (radObb * radObb) and pt.z >= (obbScan.botZ - 6.0) and pt.z <= (obbScan.topZ + 6.0) then
                    if proj < bestD then
                        bestD, bestAct, bHx, bHy, bHz = proj, act, hx, hy, hz
                        local zR = math.max(0.0, math.min(1.0, (pt.z - ap.z) / math.max(1.0, fullH)))
                        bestZPct = math.floor(zR * 100 + 0.5)
                        local yawT = act.rotation:getYaw()
                        local lX, lY = -math.cos(yawT), math.sin(yawT)
                        local fX, fY = math.sin(yawT), math.cos(yawT)
                        local signedLat = (pt.x - ap.x) * lX + (pt.y - ap.y) * lY
                        local fwdOff = (pt.x - ap.x) * fX + (pt.y - ap.y) * fY
                        local latOff = math.abs(signedLat)
                        local shItem = Actor.getEquipment(act, Actor.EQUIPMENT_SLOT.CarriedLeft)
                        local wpItem = Actor.getEquipment(act, Actor.EQUIPMENT_SLOT.CarriedRight)
                        local hasWeaponArmed = (wpItem ~= nil and wpItem:isValid() and Weapon.objectIsInstance(wpItem))
                        local hasDrawnSh = (Actor.getStance(act) == Actor.STANCE.Weapon) and shItem and shItem:isValid() and Armor.objectIsInstance(shItem) and (Armor.record(shItem).type == Armor.TYPE.Shield)
                        local isOnShield = hasDrawnSh and (signedLat >= (13.0 * s)) and (zR >= 0.42 and zR <= 0.58)
                        local isHandLat = hasWeaponArmed and (not isOnShield) and (zR > 0.45 and zR <= 0.56) and (latOff >= (10.5 * s) or fwdOff >= (8.5 * s))
                        bestZone = (zR >= 0.68) and "HEAD" or (isOnShield and "SHIELD" or ((zR <= 0.45) and "LEGS" or (isHandLat and "HAND (DISARM)" or "TORSO")))
                    end
                end
            end
        end
    end
    if bestAct then
        if pm_devModeState == 2 then
            pm_drawTarget3DBoxAndZones(bestAct, bHx, bHy, bHz, false)
        else
            local pitchDeg = math.floor(math.deg((camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0) + 0.5)
            ui.showMessage(string.format("[DEV AIM] %s | Dist=%.0f | Pitch=%d deg | Z%%=%d%% [%s] | Box(%.0f,%.0f)",
                tostring(bestAct.recordId or "actor"), bestD, pitchDeg, bestZPct, bestZone, math.max(bHx, bHy), bHz))
        end
    end
end

local function pm_reportDevHit(kind, targetActor, hitPos, segName, distVal, dmgVal, extraTag)
    if not pm_isDevHitCoordsEnabled() then return end
    if hitPos then
        pm_sendKineticFX(hitPos, 'shield_skim', false)
    end
    local hx = hitPos and string.format("%.1f", hitPos.x) or "0.0"
    local hy = hitPos and string.format("%.1f", hitPos.y) or "0.0"
    local hz = hitPos and string.format("%.1f", hitPos.z) or "0.0"
    local zPctStr = ""
    local zoneGuess = ""
    local boxInfo = ""
    if targetActor and targetActor:isValid() and hitPos then
        local ap = targetActor.position
        local s = math.max(0.1, targetActor.scale or 1.0)
        local okB, bbox = pcall(function() return targetActor:getBoundingBox() end)
        local bhx = (okB and bbox and bbox.halfSize and bbox.halfSize.x > 0) and bbox.halfSize.x or (18.0 * s)
        local bhy = (okB and bbox and bbox.halfSize and bbox.halfSize.y > 0) and bbox.halfSize.y or (18.0 * s)
        local bhz = (okB and bbox and bbox.halfSize and bbox.halfSize.z > 0) and bbox.halfSize.z or (62.0 * s)
        bhx, bhy, bhz = pm_resolveExactEntityBounds(targetActor, bhx, bhy, bhz)
        bhx, bhy, bhz = pm_getEquipmentHitboxExpansion(targetActor, bhx, bhy, bhz)
        local fullH = bhz * 2.0
        local zRatio = math.max(0.0, math.min(1.0, (hitPos.z - ap.z) / math.max(1.0, fullH)))
        zPctStr = string.format(" Z%%=%d%%", math.floor(zRatio * 100 + 0.5))
        if zRatio >= 0.68 then
            zoneGuess = "HEAD"
        elseif zRatio <= 0.45 then
            zoneGuess = "LEGS"
        else
            local yawT = targetActor.rotation:getYaw()
            local leftX, leftY = -math.cos(yawT), math.sin(yawT)
            local leftDot = ((hitPos.x - ap.x) * leftX + (hitPos.y - ap.y) * leftY)
            local halfW = math.max(4.0, math.max(bhx, bhy))
            local tWp = Actor.getEquipment(targetActor, Actor.EQUIPMENT_SLOT.CarriedRight)
            local tHasWp = (tWp ~= nil and tWp:isValid() and Weapon.objectIsInstance(tWp))
            if tHasWp and zRatio <= 0.56 and leftDot >= (10.5 * s) then zoneGuess = "LEFTHAND"
            elseif tHasWp and zRatio <= 0.56 and leftDot <= -(10.5 * s) then zoneGuess = "RIGHTHAND (DISARM)"
            else zoneGuess = "TORSO" end
        end
        boxInfo = string.format(" | Box(%.0f,%.0f)", math.max(bhx, bhy), bhz)
    end
    local pitchDeg = math.floor(math.deg((camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0) + 0.5)
    local msg = string.format("[DEV %s] XYZ=(%s, %s, %s)%s [%s] | Pitch=%d deg | Seg=%s | Dist=%.0f | Dmg=%d%s%s",
        kind, hx, hy, hz, zPctStr, zoneGuess, pitchDeg,
        tostring(segName or "MID"), tonumber(distVal or 0), math.floor(tonumber(dmgVal or 0) + 0.5),
        extraTag and (" | " .. extraTag) or "", boxInfo
    )
    pm_devStats.hits = pm_devStats.hits + 1
    if zoneGuess == 'HEAD' then pm_devStats.heads = pm_devStats.heads + 1 end
    if tostring(segName) == 'tip' then pm_devStats.tips = pm_devStats.tips + 1 end
    pm_devStats.sumDist = pm_devStats.sumDist + tonumber(distVal or 0)
    pm_devStats.maxDmg = math.max(pm_devStats.maxDmg, math.floor(tonumber(dmgVal or 0) + 0.5))
    ui.showMessage(msg)
    print(msg)
end
local function pm_checkPresetsAndMaintenance(now)
    local f8Down = (input and input.isKeyPressed and input.KEY and input.KEY.F8 and input.isKeyPressed(input.KEY.F8)) or false
    if f8Down and not pm_wasF8Pressed then
        pm_devModeState = (pm_devModeState + 1) % 4
        local isOn = (pm_devModeState > 0)
        pcall(function() betaSettings:set('enableDevHitCoords', isOn) end)
        if pm_devModeState == 1 then
            pm_devStats = { hits = 0, heads = 0, tips = 0, sumDist = 0, maxDmg = 0 }
            ui.showMessage('[DEV 1/3] Hit Coords + 5-Point 3D Blade Fan (F8 to cycle)')
        elseif pm_devModeState == 2 then
            ui.showMessage('[DEV 2/3] Live 3D Hitbox Corners & Weakpoint Rings (F8 to cycle)')
        elseif pm_devModeState == 3 then
            local hpS = Actor.stats.dynamic.health(self)
            local mgS = Actor.stats.dynamic.magicka(self)
            local ftS = Actor.stats.dynamic.fatigue(self)
            if hpS then hpS.current = hpS.base end
            if mgS then mgS.current = mgS.base end
            if ftS then ftS.current = ftS.base end
            pm_momentumStacks = 0
            self:sendEvent('PM_ClearPlayerDents', {})
            self:sendEvent('PM_CureConcussion', {})
ui.showMessage('[DEV 3/3] Combat State Reset: Full HP/MP/Fatigue + Cleared Dents/Trauma (F8=OFF)')
else
local avgD = (pm_devStats.hits > 0) and math.floor(pm_devStats.sumDist / pm_devStats.hits + 0.5) or 0
local hsPct = (pm_devStats.hits > 0) and math.floor((pm_devStats.heads / pm_devStats.hits) * 100 + 0.5) or 0
local tipPct = (pm_devStats.hits > 0) and math.floor((pm_devStats.tips / pm_devStats.hits) * 100 + 0.5) or 0
local sumMsg = string.format("[DEV OFF] Summary: Hits=%d | Head=%d%% | Tip=%d%% | AvgDist=%d | MaxDmg=%d",
pm_devStats.hits, hsPct, tipPct, avgD, pm_devStats.maxDmg)
ui.showMessage(sumMsg)
print(sumMsg)
end
print('[PM-DEV] Dev Mode State: ' .. tostring(pm_devModeState))
end
pm_wasF8Pressed = f8Down
    pm_updateDevReticleScanner(now)
    pm_updateDrawnWeaponSpeed(now)
    pm_syncBetaFlagsToActors(now)
    pm_updateSlipAndEnemySwings(now)
end

local function pm_processSwingHits(hits, currYaw, prevYaw)
    local maxExtraHits = pm_isDaggerWeaponPlayer(activeSwing.weapon) and 0 or (pm_isOneHandCleaveWeapon(activeSwing.weapon) and 1 or getSetting('maxExtraHits', 4))
    local decay = activeSwing.decayRate or getSetting('damageDecay', 0.65)
    local nonLethal = getSetting('nonLethalSecondary', true)

    for _, entry in ipairs(hits) do
        if activeSwing.blocked or activeSwing.extraHits >= maxExtraHits then break end

        local nowHitChk = core.getSimulationTime()
        if (nowHitChk - (pm_lastTargetHitTime[entry.actor.id] or -10)) < 0.55 then
            activeSwing.hitIds[entry.actor.id] = true
            goto continue_swing_hit
        end
        pm_lastTargetHitTime[entry.actor.id] = nowHitChk
        activeSwing.hitIds[entry.actor.id] = true

        local singleTargetDrag = isSingleTargetDragWeapon(activeSwing.weapon)
        local isFirstTargetOfSwing = not activeSwing.hasFirstTarget
        if isFirstTargetOfSwing then
            activeSwing.hasFirstTarget = true
            activeSwing.isWhiffStart = false
        else
            activeSwing.extraHits = activeSwing.extraHits + 1
        if not isFirstTargetOfSwing and activeSwing.extraHits == 1 and getBeta('enableMomentumPoise', true) then
            pm_momentumStacks = math.min(4, pm_momentumStacks + 1)
        end
            local stepDecay = decay
            if activeSwing.extraHits >= 3 then
                stepDecay = stepDecay * 0.45
            end
            activeSwing.currentDamage = activeSwing.currentDamage * stepDecay
        end

        local sweetMult, fatigueBonus, armorPen, hitSegment, segProf = getSweetSpotProfile(
            activeSwing.weapon,
            entry.dist or activeSwing.maxRange,
            activeSwing.maxRange,
            isFirstTargetOfSwing
        )
        local formFactor = pm_getFatigueFormFactor()
        if sweetMult > 1.0 then
            sweetMult = 1.0 + ((sweetMult - 1.0) * formFactor)
        end
        fatigueBonus = math.floor(fatigueBonus * formFactor + 0.5)
        armorPen = armorPen * formFactor
        if (sweetMult > 1.05 or armorPen >= 0.20) and pm_stingTimer <= 0 and camera and camera.setExtraPitch then
            pm_stingTimer = 0.11; pm_stingDuration = 0.11
            pm_stingPitch = -0.018 * math.max(0.0, getSetting('impactRecoilScale', 1.0))
            pm_stingRoll  = 0.0
        end
        -- 1. Crossed Swings (Active Blade Clash with 2.2s cooldown & cut-through on win)
        local nowClash = core.getSimulationTime()
        if isFirstTargetOfSwing and getBeta('enableBladeClash', true) and pm_enemySwingTracker[entry.actor.id] and (nowClash - (pm_lastClashTime or -10)) >= 1.5 then
            pm_lastClashTime = nowClash
            local clashPos = (self.position + entry.actor.position) * 0.5 + util.vector3(0, 0, 96)
            local wfClash = getWeightFactor(activeSwing.weapon)
            local wRecClash = (activeSwing.weapon and activeSwing.weapon:isValid() and Weapon.objectIsInstance(activeSwing.weapon)) and Weapon.record(activeSwing.weapon) or nil
            local wtClash = wRecClash and wRecClash.type or nil
            local isBluntOrAxe = (wtClash == Weapon.TYPE.BluntOneHand or wtClash == Weapon.TYPE.BluntTwoClose or wtClash == Weapon.TYPE.BluntTwoWide or wtClash == Weapon.TYPE.AxeOneHand or wtClash == Weapon.TYPE.AxeTwoHand)
            local wepPoiseBonus = (8 + wfClash * 10) + (isBluntOrAxe and 4 or 0)
            local myPoise = (Actor.stats.attributes.strength(self).modified * 0.6) + (pm_momentumStacks * 14) + ((activeSwing.charge or 0.5) * 25) + wepPoiseBonus
            local foeStr = (Actor.stats and Actor.stats.attributes and Actor.stats.attributes.strength(entry.actor).modified) or 50
            local foePoise = foeStr * 0.62
            pm_sendKineticFX(clashPos, 'clash', true)
            pm_nativeRumble(0.85, 0.90, 140)
            local wonClash = myPoise >= foePoise
            local clashFatDrain = wonClash and (isBluntOrAxe and 24 or 20) or (isBluntOrAxe and 14 or 10)
            local clashChipDmg = wonClash and math.max(5, math.floor((activeSwing.currentDamage or 10) * 0.50)) or 0
            entry.actor:sendEvent('PM_BladeClashResult', {
                attacker = self,
                wonByPlayer = wonClash,
                pushDist = wonClash and 46 or 20,
                fatigueDrain = clashFatDrain,
                chipDmg = clashChipDmg,
            })
            if wonClash then
                riposteExpiresAt = nowClash + 1.25
                if getBeta('enableMomentumPoise', true) then pm_momentumStacks = math.min(4, pm_momentumStacks + 1) end
                if genSettings:get('showMessages') == true then
                    ui.showMessage('Blade Clash! Cut Through & Riposte Ready!')
                end
                -- Cut straight through on a won clash so sword sweeps still cleave crowds
                activeSwing.currentDamage = (activeSwing.currentDamage or 10) * 0.68
            else
                if genSettings:get('showMessages') == true then
                    ui.showMessage('Blade Clash! Deflected!')
                end
                pm_stingTimer = 0.14; pm_stingDuration = 0.14; pm_stingPitch = -0.025; pm_stingRoll = 0.015
                finishSwing()
                return
            end
        end

        -- 2. Per-Weapon 3-Segment Physical Hitbox: Hilt/Grip Shove vs. Shaft/Mid-Blade vs. Tip/Head
        local isHandleHit = false
        if isFirstTargetOfSwing and getBeta('enableHandleStrikes', true) and hitSegment == 'hilt' and segProf then
            isHandleHit = true
            singleTargetDrag = true
            local impactPos = entry.actor.position + util.vector3(0, 0, 88)
            pm_sendKineticFX(impactPos, 'handle_thud', false)
            entry.actor:sendEvent('PM_HandleShove', {
                attacker = self,
                pushDist = segProf.hiltPush or 32.0,
                poiseDamage = segProf.hiltPoise or 22,
            })
        end

        -- 3. Momentum Chain & 1H Sidestep Slip-Counter bonuses
        local momMult = 1.0
        if getBeta('enableMomentumPoise', true) and not isHandleHit then
            momMult = 1.0 + (pm_momentumStacks * (getBeta('momentumDmgPct', 4.5) * 0.01))
            if isFirstTargetOfSwing then
                pm_momentumStacks = math.min(4, pm_momentumStacks + 1)
            end
        end

        local slipMult = 1.0
        if getBeta('enableSlipCounter1H', true) and pm_isOneHandCleaveWeapon(activeSwing.weapon) and core.getSimulationTime() <= pm_slipCounterUntil then
            isSlipCounter = true
            pm_slipCounterUntil = 0
            slipMult = 1.25
            fatigueBonus = fatigueBonus + 16
        end

        local plungeMult = 1.0
        if getBeta('enablePlungeAndLunge', true) and not isHandleHit then
            local okGnd, onGnd = pcall(function() return Actor.isOnGround and Actor.isOnGround(self) end); local isAirborne = (okGnd and onGnd == false)
            local heightAdv = (self.position.z - entry.actor.position.z)
            if isAirborne or heightAdv >= 36.0 then
                plungeMult = isAirborne and 1.22 or 1.15
                fatigueBonus = fatigueBonus + (isAirborne and 12 or 7)
                if isFirstTargetOfSwing and getBeta('enableMomentumPoise', true) then
                    pm_momentumStacks = math.min(4, pm_momentumStacks + 1)
                end
            end
            local fwdMove = (self.controls and self.controls.movement) or 0
            if fwdMove > 0.5 then
                plungeMult = plungeMult * 1.12
                fatigueBonus = fatigueBonus + 8
            elseif fwdMove < -0.5 then
                plungeMult = plungeMult * 0.90
            end
        end

        if isFirstTargetOfSwing and sweetMult > 1.05 and not isHandleHit then
            activeSwing.currentDamage = activeSwing.currentDamage * 1.15
        end

        local rhythmMult = (activeSwing.isRhythmChain and not isHandleHit) and 1.10 or 1.0
        if activeSwing.isRhythmChain and not isHandleHit then
            fatigueBonus = fatigueBonus + 6
        end
        local turnDelta = math.abs(normalizeAngle(currYaw - prevYaw))
        local torqueMult = (not isHandleHit and turnDelta >= 0.04) and (1.0 + math.min(0.15, (turnDelta - 0.04) * 0.75)) or 1.0

        local grazeMult = 1.0
        if not isHandleHit and activeSwing.startTime and activeSwing.endTime and activeSwing.endTime > activeSwing.startTime then
            local curNow = core.getSimulationTime()
            local swingProgress = (curNow - activeSwing.startTime) / (activeSwing.endTime - activeSwing.startTime)
            if swingProgress >= 0.75 then
                grazeMult = 0.75
                fatigueBonus = math.floor(fatigueBonus * 0.75)
            end
        end
        local combinedMult = math.min(1.20, sweetMult * momMult * slipMult * plungeMult * rhythmMult * torqueMult * grazeMult)
        local dmg = math.floor(activeSwing.currentDamage * combinedMult)
        if dmg < MIN_DAMAGE then
            finishSwing()
            return
        end

        if (dmg or 0) >= 18 then pm_nativeShockwave(pm_getVrHandYaw and pm_getVrHandYaw() or self.rotation:getYaw(), 780, 160) end
        local hitPitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch()
        local hitCp = math.cos(hitPitch)
        local hitDir = util.vector3(math.sin(currYaw) * hitCp, math.cos(currYaw) * hitCp, -math.sin(hitPitch))
        local hitDist = math.max(24.0, entry.dist or activeSwing.maxRange or 90.0)
        local swingHitPos = entry.exactHitPos or (self.position + util.vector3(0, 0, 114.0) + (hitDir * hitDist))
        pm_nativeRumble(math.min(1.0, 0.25 + (dmg or 10)/70.0), math.min(1.0, 0.35 + (dmg or 10)/60.0), 110); entry.actor:sendEvent('WeaponCleave_TakeHit', {
            attacker = self,
            weapon = (activeSwing.weapon and activeSwing.weapon:isValid()) and activeSwing.weapon or nil,
            damage = math.max(1, math.floor(dmg * pm_getNativeFlickMult() * consumeRiposteMult() + 0.5)),
            fatigueDamage = fatigueBonus,
            armorPen = armorPen,
            isFirstTarget = isFirstTargetOfSwing,
            nonLethal = nonLethal,
            momentumStacks = pm_momentumStacks,
            isHandleHit = isHandleHit,
            hitPos = swingHitPos,
        })
        pm_reportDevHit('MELEE', entry.actor, swingHitPos, hitSegment or (isHandleHit and 'HANDLE' or 'BLADE'), hitDist, dmg, activeSwing.attackType)
        if singleTargetDrag then
            finishSwing()
            return
        end
        ::continue_swing_hit::
    end
end

local PROJECTILE_HITBOX_PROFILES = {
    [Weapon.TYPE.MarksmanBow]      = { radius = 10.0, speed = 2200.0, maxRange = 2800.0, grace = 0.065 },
    [Weapon.TYPE.MarksmanCrossbow] = { radius = 9.0,  speed = 2800.0, maxRange = 3200.0, grace = 0.055 },
    [Weapon.TYPE.MarksmanThrown]   = { radius = 14.0, speed = 1750.0, maxRange = 1900.0, grace = 0.065 },
}
local activeProjectile = nil
local wasProjHeld = false
local projWindupStart = 0

local function pm_getProjectileBaseDamage(weapon, charge)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return 8 end
    local rec = Weapon.record(weapon)
    if not rec then return 8 end
    local minD = rec.chopMinDamage or rec.slashMinDamage or rec.thrustMinDamage or 4
    local maxD = rec.chopMaxDamage or rec.slashMaxDamage or rec.thrustMaxDamage or minD
    local dmg = minD + ((maxD - minD) * charge)
    if rec.type == Weapon.TYPE.MarksmanBow or rec.type == Weapon.TYPE.MarksmanCrossbow then
        local ammo = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.Ammunition)
        if ammo and ammo:isValid() and Weapon.objectIsInstance(ammo) then
            local aRec = Weapon.record(ammo)
            if aRec then
                local aMin = aRec.chopMinDamage or aRec.slashMinDamage or aRec.thrustMinDamage or 0
                local aMax = aRec.chopMaxDamage or aRec.slashMaxDamage or aRec.thrustMaxDamage or aMin
                dmg = dmg + aMin + ((aMax - aMin) * charge)
            end
        end
    end
    return math.max(4, math.floor(dmg + 0.5))
end

local function pm_evalProjectileSegment3D(actor, segA, segB, projRadius)
    if (not types.NPC.objectIsInstance(actor) and not types.Creature.objectIsInstance(actor)) or Actor.isDead(actor) then return nil end
    local ap = actor.position
    local hx, hy, height = 22.0, 22.0, 124.0
    if actor.getBoundingBox then
        local okB, box = pcall(function() return actor:getBoundingBox() end)
        if okB and box and box.halfSize then
            hx = math.max(14.0, math.min(55.0, box.halfSize.x or 22.0))
            hy = math.max(14.0, math.min(55.0, box.halfSize.y or 22.0))
            height = math.max(48.0, math.min(220.0, (box.halfSize.z or 62.0) * 2.0))
        end
    end
    local hzProj = height * 0.5
    hx, hy, hzProj = pm_getEquipmentHitboxExpansion(actor, hx, hy, hzProj)
    height = hzProj * 2.0
    local actorR = math.max(hx, hy) + projRadius
    local abx, aby, abz = segB.x - segA.x, segB.y - segA.y, segB.z - segA.z
    local abLen2 = abx * abx + aby * aby + abz * abz
    local t = 0.0
    if abLen2 > 0.0001 then
        t = ((ap.x - segA.x) * abx + (ap.y - segA.y) * aby + ((ap.z + height * 0.55) - segA.z) * abz) / abLen2
        t = math.max(0.0, math.min(1.0, t))
    end
    local cx = segA.x + abx * t
    local cy = segA.y + aby * t
    local cz = segA.z + abz * t
    if cz < (ap.z - projRadius) or cz > (ap.z + height + projRadius) then
        return nil
    end
    local dx, dy = ap.x - cx, ap.y - cy
    local dist2 = dx * dx + dy * dy
    if dist2 <= (actorR * actorR) then
        return math.sqrt(dist2), util.vector3(cx, cy, cz)
    end
    return nil
end

local function pm_updateProjectileHitbox(weapon, now)
    do activeProjectile = nil; wasProjHeld = false; return end
    local rec = (weapon and weapon:isValid() and Weapon.objectIsInstance(weapon)) and Weapon.record(weapon) or nil
    local genP = (weapon and weapon:isValid()) and pm_getCustomHitbox(weapon) or nil
    local baseP = rec and PROJECTILE_HITBOX_PROFILES[rec.type] or nil
    local prof = (genP and genP.isRanged and baseP and { radius = genP.projRadius or baseP.radius, speed = baseP.speed, maxRange = baseP.maxRange, grace = baseP.grace }) or baseP
    local held = isUsePressed()

    if prof then
        if held and not wasProjHeld then
            projWindupStart = now
        elseif wasProjHeld and not held then
            local holdDur = now - projWindupStart
            local fullChargeWindow = (rec.type == Weapon.TYPE.MarksmanThrown) and 0.38 or 0.85
            local charge = (rec.type == Weapon.TYPE.MarksmanCrossbow) and 1.0 or math.min(1.0, math.max(0.35, holdDur / fullChargeWindow))
            local yaw = self.rotation:getYaw()
            local pitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch()
            local cp = math.cos(pitch)
            local dir = util.vector3(math.sin(yaw) * cp, math.cos(yaw) * cp, -math.sin(pitch)):normalize()
            local eye = self.position + util.vector3(0, 0, 110) + (dir * 24)
            activeProjectile = {
                weapon = weapon,
                prof = prof,
                origin = eye,
                dir = dir,
                launchTime = now,
                lastDist = 0.0,
                damage = pm_getProjectileBaseDamage(weapon, charge),
            }
        end
        wasProjHeld = held
    else
        wasProjHeld = false
    end

    if not activeProjectile then return end
    local p = activeProjectile
    local elapsed = now - p.launchTime
    if elapsed < (p.prof.grace or 0.06) then return end

    local currDist = math.min(p.prof.maxRange, elapsed * p.prof.speed)
    if currDist <= p.lastDist then
        if currDist >= p.prof.maxRange then activeProjectile = nil end
        return
    end

    local segA = p.origin + (p.dir * p.lastDist)
    local segB = p.origin + (p.dir * currDist)
    p.lastDist = currDist

    if pm_isDevHitCoordsEnabled() then
        pm_sendKineticFX(segB, 'shield_skim', false)
    end
    -- Stop at solid geometry/walls so projectiles never clip through cover
    local okWall, wallRay = pcall(nearby.castRay, segA, segB, { ignore = self })
    if okWall and wallRay and wallRay.hit and not wallRay.hitObject then
        activeProjectile = nil
        return
    end

    local bestActor, bestDist, bestImpact = nil, 99999, nil
    for _, actor in ipairs(nearby.actors) do
        if actor:isValid() and actor.id ~= self.id and not Actor.isDead(actor) and not pm_isProtectedAllyInCombat(actor) then
            local d, impPos = pm_evalProjectileSegment3D(actor, segA, segB, p.prof.radius)
            if d and d < bestDist then
                bestDist = d
                bestActor = actor
                bestImpact = impPos
            end
        end
    end

    if bestActor then
        activeProjectile = nil
        local finalDmg = math.max(1, math.floor(p.damage * pm_getNativeFlickMult() + 0.5))
        pm_nativeRumble(0.45, 0.55, 85)
        bestActor:sendEvent('WeaponCleave_TakeHit', {
            attacker = self,
            weapon = (p.weapon and p.weapon:isValid()) and p.weapon or nil,
            damage = finalDmg,
            fatigueDamage = 10,
            armorPen = 0.08,
            isFirstTarget = true,
            nonLethal = false,
            isProjectile = true,
            hitPos = bestImpact,
        })
        pm_reportDevHit('PROJECTILE', bestActor, bestImpact, 'ARROW', bestDist, finalDmg, 'ranged')
        return
    end

    if currDist >= p.prof.maxRange then
        activeProjectile = nil
    end
end
local pm_stanceSprintLockUntil = 0

local function onUpdate(dt)
    if not self.cell then return end
    local now = core.getSimulationTime()
    if genSettings:get('masterModEnabled') == false then
        if activeSwing then finishSwing() end
        pm_clearWeaponBurden()
        pm_syncBetaFlagsToActors(now)
        return
    end
    pm_checkPresetsAndMaintenance(now)
    if camera and camera.getPitch then local cpVal = camera.getPitch(); if math.abs(cpVal - (pm_lastSyncedPitch or 999)) >= 0.03 then pm_lastSyncedPitch = cpVal; for _, act in ipairs(nearby.actors) do if act:isValid() and act.id ~= self.id then act:sendEvent('PM_SyncPlayerPitch', { pitch = cpVal }) end end end end
    local inWeaponStance = (Actor.getStance(self) == Actor.STANCE.Weapon)

    if inWeaponStance ~= wasInWeaponStance then
        pm_stanceSprintLockUntil = now + 0.35
    end
    local fatStat = Actor.stats and Actor.stats.dynamic and Actor.stats.dynamic.fatigue(self)
    if fatStat and fatStat.base and fatStat.base > 0 then
        local fatPct = fatStat.current / fatStat.base
        if fatPct < 0.15 then
            pm_fatigueSprintLocked = true
        elseif fatPct >= 0.20 then
            pm_fatigueSprintLocked = false
        end
    else
        pm_fatigueSprintLocked = false
    end
    if self.controls and (pm_fatigueSprintLocked or now < pm_stanceSprintLockUntil or activeSwing ~= nil or pendingRelease ~= nil or (isUsePressed() and inWeaponStance)) then
        self.controls.run = false
    end
    if not getSetting('enabled', true) then
        activeSwing = nil
        wasAttackHeld = false
        pendingRelease = nil
        return
    end

    pm_updateHandSting(dt)
    if pm_swingDragTimer > 0 then
        pm_swingDragTimer = pm_swingDragTimer - math.max(0, dt or 0)
        if pm_swingDragTimer <= 0 and pm_swingDragAmt > 0 then
            local spd = Actor.stats and Actor.stats.attributes and Actor.stats.attributes.speed(self)
            if spd then spd.modifier = (spd.modifier or 0) + pm_swingDragAmt end
            pm_swingDragAmt = 0
        end
    end


    if inWeaponStance and not wasInWeaponStance then
        stanceReadyTime = now + 0.25
    end
    wasInWeaponStance = inWeaponStance

    local weapon = inWeaponStance and Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight) or nil
    pm_updateProjectileHitbox(weapon, now)
    local validTwoHander = isDragEligibleWeapon(weapon)

    if not validTwoHander or now < stanceReadyTime then
        if activeSwing and not validTwoHander then finishSwing() end
        wasAttackHeld = false
        pendingRelease = nil
        return
    end

    local held = isUsePressed()
    local togglePressed = input and input.ACTION and input.ACTION.ToggleWeapon and input.isActionPressed(input.ACTION.ToggleWeapon)
    if getBeta('enableSwingFeints', true) and togglePressed and (held or wasAttackHeld or (activeSwing and not activeSwing.hasFirstTarget and (now - lastSwingStartTime) <= 0.16)) then
        activeSwing = nil
        pendingRelease = nil
        wasAttackHeld = false
        stanceReadyTime = now + 0.45
        lastSwingStartTime = now - (getSetting('swingCooldown', 1.0) * 0.45)
        local fat = Actor.stats and Actor.stats.dynamic and Actor.stats.dynamic.fatigue(self)
        if fat then fat.current = math.max(0, fat.current - 6) end
        pcall(core.sound.playSound3d, 'Item Weapon Longblade Up', self, { volume = 0.70, pitch = 1.18 })
        if genSettings:get('showMessages') == true and I.OpenMWNative and I.OpenMWNative.setOverlayBanner then
            I.OpenMWNative.setOverlayBanner("SWING FEINTED!", 900)
        end
        return
    end

    if held then
        pendingRelease = nil
        if not wasAttackHeld then
            windupStart = now
        end
    elseif wasAttackHeld and not held then
        lastChargeDuration = now - windupStart
        local isGeneratedGripRecord = weapon and weapon:isValid() and (string.find(tostring(weapon.recordId or ""), "^Generated:") ~= nil)
        if not isGeneratedGripRecord then
            local is1H = pm_isOneHandCleaveWeapon(weapon) or pm_isDaggerWeaponPlayer(weapon)
            local cooldown = getSetting('swingCooldown', 1.0) * getWeaponCooldownMult(weapon) * (is1H and 1.25 or 1.0) * (pm_fatigueSprintLocked and 1.15 or 1.0)
            local staffChargeOk = (not isStaffWeapon(weapon)) or (lastChargeDuration >= 1.0)
            if staffChargeOk and getSetting('allowWhiffDrag', true) and (now - lastSwingStartTime) >= cooldown then
                local charge = math.min(1.0, math.max(0.35, (now - windupStart) / (0.65 * getHeavyWeaponSwingMult(weapon))))
                local graceDelay = is1H and 0.13 or 0.0
                pendingRelease = {
                    activateAt = now + graceDelay,
                    expires = now + graceDelay + 0.12,
                    charge = charge,
                }
            end
        end
    end
    wasAttackHeld = held

    if pendingRelease and not held then
        if now > pendingRelease.expires or activeSwing or (now - (pm_lastNativeCleaveTime or -100)) < 0.45 then
            pendingRelease = nil
        elseif now >= (pendingRelease.activateAt or 0) and (pm_isOneHandCleaveWeapon(weapon) or pm_isDaggerWeaponPlayer(weapon) or isSingleTargetDragWeapon(weapon) or isTwoHandAnimPlaying()) then
            local baseDmg = getWhiffBaseDamage(weapon, pendingRelease.charge)

            local sincePrevEnd = now - (pm_lastSwingEndTime or -10)
            local isRhythmChain = (sincePrevEnd >= 0.15 and sincePrevEnd <= 0.65)
            local whiffWin = math.min(getSetting('swingWindow', 0.40), 0.24)
            lastSwingStartTime = now
            activeSwing = {
                startTime = now,
                endTime = now + whiffWin,
                isRhythmChain = isRhythmChain,
                weapon = weapon,
                currentDamage = baseDmg,
                decayRate = pm_isOneHandCleaveWeapon(weapon) and 0.45 or getEffectiveDecay(weapon),
                maxRange = pm_isOneHandCleaveWeapon(weapon) and math.max(getSetting('oneHandCleaveRange', PM_1H_CLEAVE_RANGE), getReach(weapon) * 0.88) or getReach(weapon),
                prevYaw = self.rotation:getYaw(),
                totalYawDrag = 0.0,
                dragSign = 0,
                extraHits = 0,
                hasFirstTarget = false,
                blocked = false,
                hitIds = { [self.id] = true },
                isWhiffStart = true,
                charge = pendingRelease.charge,
            }
            pendingRelease = nil
        end
    end

    if not activeSwing then return end
    if not activeSwing.hasFirstTarget and pm_checkWallStrike(activeSwing) then
        activeSwing.wallHit = true
        activeSwing.blocked = true
    end

    local maxExtraHits = pm_isDaggerWeaponPlayer(activeSwing.weapon) and 0 or (pm_isOneHandCleaveWeapon(activeSwing.weapon) and 1 or getSetting('maxExtraHits', 4))
    if (activeSwing.weapon and not activeSwing.weapon:isValid())
       or now >= activeSwing.endTime
       or activeSwing.blocked
       or activeSwing.extraHits >= maxExtraHits then
        pm_lastSwingEndTime = now
        finishSwing()
        return
    end

    local genSwing = (activeSwing.weapon and activeSwing.weapon:isValid() and PM_GENERATED_HITBOXES) and PM_GENERATED_HITBOXES[string.lower(tostring(activeSwing.weapon.recordId or ''))] or nil
    local coneCos = (genSwing and genSwing.coneCos) or getSetting('bladeArcCos', 0.88)
    local currYaw = self.rotation:getYaw()
    local currPitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch()
    if (currPitch or 0) <= -0.45 then
        coneCos = math.max(coneCos, 0.95)
    end
    local prevYaw = activeSwing.prevYaw or currYaw
    local myPos = self.position
    local stepYawDelta = normalizeAngle(currYaw - prevYaw)
    activeSwing.totalYawDrag = (activeSwing.totalYawDrag or 0.0) + math.abs(stepYawDelta)
    if math.abs(stepYawDelta) >= 0.012 then
        activeSwing.dragSign = (stepYawDelta > 0) and 1 or -1
    end
    local hits = {}

    local cullPad = (activeSwing.maxRange or 180) + 90
    for _, actor in ipairs(nearby.actors) do
        if actor.id ~= self.id and not activeSwing.hitIds[actor.id] and actor:isValid() then
            local ap = actor.position
            if math.abs(ap.x - myPos.x) <= cullPad and math.abs(ap.y - myPos.y) <= cullPad and math.abs(ap.z - myPos.z) <= cullPad
               and not Actor.isDead(actor) and not pm_isProtectedAllyInCombat(actor) then

            local dist, dx, dy = pm_evalActor3DHitbox(actor, myPos, activeSwing.maxRange, currPitch)
            if (not dist) and (activeSwing.hasFirstTarget or #hits > 0) and (activeSwing.attackType ~= 'thrust') and not pm_isDaggerWeaponPlayer(activeSwing.weapon) then
                local cdx = ap.x - myPos.x
                local cdy = ap.y - myPos.y
                local cDist = math.sqrt(cdx * cdx + cdy * cdy)
                local cReach = activeSwing.maxRange + 26.0
                if cDist > 1.0 and cDist <= cReach and math.abs(ap.z - myPos.z) <= 135.0 then
                    local cYaw = math.atan2(cdx, cdy)
                    local relC = math.abs(normalizeAngle(cYaw - currYaw))
                    local maxCleaveArc = isTwoHandedMeleeWeapon(activeSwing.weapon) and 0.56 or 0.40
                    if relC <= maxCleaveArc then
                        local eyePos = myPos + util.vector3(0, 0, 105.0)
                        local tgtPos = ap + util.vector3(0, 0, 75.0)
                        local okLos, rayRes = pcall(nearby.castRay, eyePos, tgtPos, { collisionType = nearby.COLLISION_TYPE.World })
                        if not (okLos and rayRes and rayRes.hit) then
                            dist = math.max(18.0, cDist - 18.0)
                            dx = cdx
                            dy = cdy
                        end
                    end
                end
            end
            if dist then
                local targetYaw = math.atan2(dx, dy)
                local arcOk = false
                if not activeSwing.hasFirstTarget then
                    arcOk = isInSweptArc(targetYaw, prevYaw, currYaw, coneCos)
                else
                    local hasDragged = ((activeSwing.totalYawDrag or 0.0) >= 0.08) and (math.abs(stepYawDelta) >= 0.012)
                    local relBlade = normalizeAngle(targetYaw - currYaw)
                    local maxSecArc = isTwoHandedMeleeWeapon(activeSwing.weapon) and 0.56 or 0.40; arcOk = (activeSwing.attackType ~= 'thrust' and not pm_isDaggerWeaponPlayer(activeSwing.weapon) and math.abs(relBlade) <= maxSecArc) or (hasDragged and math.abs(relBlade) <= 0.35)
                end
                if arcOk then
                    table.insert(hits, {
                        actor = actor,
                        dist = dist,
                        sweepOrder = math.abs(normalizeAngle(targetYaw - prevYaw)),
                    })
                end
            end
            end
        end
    end

    activeSwing.prevYaw = currYaw
    if #hits == 0 then return end

    table.sort(hits, function(a, b) return a.sweepOrder < b.sweepOrder end)

    pm_processSwingHits(hits, currYaw, prevYaw)
end


consumeRiposteMult = function()
    local now = core.getSimulationTime()
    if riposteExpiresAt > now then
        riposteExpiresAt = 0
        return 1.30
    end
    return 1.0
end

local function reset()
    pm_lastTargetHitTime = {}
    pm_momentumStacks = 0; pm_slipCounterUntil = 0; pm_fatigueSprintLocked = false; pm_stanceSprintLockUntil = 0
    activeSwing = nil
    wasAttackHeld = false
    wasInWeaponStance = false
    stanceReadyTime = 0
    windupStart = 0
    pendingRelease = nil
    activeProjectile = nil
    wasProjHeld = false
    projWindupStart = 0
    lastSwingStartTime = -100
    lastChargeDuration = 0
end

return {
    engineHandlers = {
        onUpdate = function(dt) pm_profBegin('PrecisionMomentum_Update'); onUpdate(dt); pm_profEnd('PrecisionMomentum_Update') end,
        onSave = function()
            return {
                pm_appliedBurdenAmt = pm_appliedBurdenAmt,
                pm_swingDragAmt = pm_swingDragAmt,
            }
        end,
        onLoad = function(data)
            local spd = Actor.stats and Actor.stats.attributes and Actor.stats.attributes.speed(self)
            if spd and data then
                local savedBurden = data.pm_appliedBurdenAmt or 0
                local savedDrag = data.pm_swingDragAmt or 0
                if (savedBurden + savedDrag) > 0 then
                    spd.modifier = (spd.modifier or 0) + savedBurden + savedDrag
                end
            end
            pm_appliedBurdenAmt = 0
            pm_swingDragAmt = 0
            pm_swingDragTimer = 0
            reset()
        end,
        onInit = reset,
        onTeleported = reset,
        onInactive = reset,
    },
    eventHandlers = {
        WeaponCleave_Trigger = onCleaveTrigger,
        PM_DevProjectileHit = function(d)
            if d and d.target and d.target:isValid() then
                pm_reportDevHit('PROJECTILE', d.target, d.hitPos, d.zone or 'ARROW', d.dist or 0, d.dmg or 0, 'ranged')
            end
        end,
        WeaponCleave_ShieldBlocked = onShieldBlocked,
        WeaponCleave_ReceiveDrag = function(data)
            local slow = (data and data.slowAmount) or 12
            local dur = (data and data.duration) or 1.0
            local spd = Actor.stats and Actor.stats.attributes and Actor.stats.attributes.speed(self)
            if spd and slow > 0 then
                if pm_swingDragAmt > 0 then
                    spd.modifier = (spd.modifier or 0) + pm_swingDragAmt
                end
                pm_swingDragAmt = math.min(60, slow)
                spd.modifier = (spd.modifier or 0) - pm_swingDragAmt
                pm_swingDragTimer = math.max(pm_swingDragTimer, dur)
            end
            pm_hasActiveBurden = true
        end,
        PM_ReceiveWeaponBurden = function(data)
            pm_hasActiveBurden = true
        end,
        WeaponCleave_GrantRiposte = function(data)
            local dur = (data and data.duration) or 1.6
            riposteExpiresAt = core.getSimulationTime() + dur
        end,
    }
}
