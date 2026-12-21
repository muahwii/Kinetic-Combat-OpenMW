local pm_npcBetaFlags = { masterModEnabled = true, enableLimbTrauma = true, enableSmartAI = true }
local pm_traumaTimers = { weapon_arm = 0, shield_arm = 0, leg = 0, head = 0 }
local pm_zoneDents = { head = 0, torso = 0, leftarm = 0, rightarm = 0, legs = 0 }
local pm_prevHpTrack = nil
local pm_hesitateTimer = 0
local pm_squadMove = 0
local pm_squadSide = 0
local pm_squadSprint = false
local pm_isRetreating = false
local pm_strafeDir = 0
local pm_strafeHoldTimer = 0
local pm_smoothMove = 0
local pm_smoothSide = 0

local function pm_scaledYawChange(targetYaw, currentYaw, maxRate, kp, dt)
    local diffY = targetYaw - currentYaw
    while diffY > math.pi do diffY = diffY - (2 * math.pi) end
    while diffY < -math.pi do diffY = diffY + (2 * math.pi) end
    local maxStep = maxRate * dt
    local step = diffY * math.min(1, kp * dt)
    return math.max(-maxStep, math.min(maxStep, step))
end
local pm_retreatYaw = nil
local pm_isBacklineHealer = false
local pm_isBacklineCaster = false
local pm_isRecoveringMana = false
local pm_healerChannelTimer = 0
local pm_healerSpellChecked = false
local pm_healerHasSpell = false
local pm_casterChannelTimer = 0
local pm_casterSpellPicked = false
local pm_lastGroupHealTime = -10
local pm_lastCasterVolley = -10
local pm_lastManaTick = -10
local self = require('openmw.self')
local types = require('openmw.types')
local util = require('openmw.util')
local core = require('openmw.core')
local nearby = require('openmw.nearby')
local I = require('openmw.interfaces')

local function getNearestPlayer()
    local bestPlayer, bestDist = nil, math.huge
    if not nearby or not nearby.players then return nil, bestDist end
    for _, p in ipairs(nearby.players) do
        if p and p:isValid() then
            local d = (p.position - self.position):length()
            if d < bestDist then
                bestDist = d
                bestPlayer = p
            end
        end
    end
    return bestPlayer, bestDist
end

-- NPC Aiming AI
local TARGET_INTERVAL = 0.45
local timer = 0
local desiredDirection = nil

local AIM_ROLL_CHEST_MAX = 55    -- 55% Chest
local AIM_ROLL_HEAD_MAX  = 70    -- 15% Head (Chop)
local AIM_ROLL_ARMS_MAX  = 85    -- 15% Arms (Slash)
                                 -- 15% Legs (Thrust)

-- Ranged Hitbox Thresholds (when Player shoots NPC)
local HEAD_THRESHOLD = 0.84
local LEGS_THRESHOLD = 0.36
local ARM_MIN_RATIO = 0.38
local ARM_MAX_RATIO = 0.80
local ARM_LATERAL_MIN = 13.0

-- Rate Limiting per NPC
local MAX_WEAKPOINTS_PER_MIN = 4
local WEAKPOINT_COOLDOWN = 4.0
local HEAD_SWING_LOCKOUT = 2

-- Roll 2: Proc Chance
local PROC_CHANCE = {
    head = 15,
    arm  = 20,
    legs = 25,
}

-- Per-Slot Armor Tuning
local SLOT_AR_DMG_REDUCTION = 0.15
local SLOT_AR_BLOCK_MULT = 0.65
local SLOT_AR_MAX_BLOCK = 65

-- Damage & Debuff Tuning
local HEAD_DMG_MULT = 1.45
local HEAD_FATIGUE_BONUS = 18
local HEAD_INT_PENALTY = 10
local HEAD_DEBUFF_DURATION = 2.0

local ARM_DMG_MULT = 0.85
local ARM_FATIGUE_BONUS = 12

local LEGS_DMG_MULT = 1.0
local LEGS_FATIGUE_BONUS = 15

local RANGED_TYPES = {
    [types.Weapon.TYPE.MarksmanBow] = true,
    [types.Weapon.TYPE.MarksmanCrossbow] = true,
    [types.Weapon.TYPE.MarksmanThrown] = true,
}
local function isStaffWeapon(weapon)
    if not weapon or not weapon:isValid() or not types.Weapon.objectIsInstance(weapon) then return false end
    local rec = types.Weapon.record(weapon)
    return rec and rec.type == types.Weapon.TYPE.BluntTwoWide
end

local function isSpearWeapon(weapon)
    if not weapon or not weapon:isValid() or not types.Weapon.objectIsInstance(weapon) then return false end
    local rec = types.Weapon.record(weapon)
    return rec and rec.type == types.Weapon.TYPE.SpearTwoWide
end

local ZONE_SLOTS = {
    head  = { types.Actor.EQUIPMENT_SLOT.Helmet },
    torso = { types.Actor.EQUIPMENT_SLOT.Cuirass },
    arm   = {
        types.Actor.EQUIPMENT_SLOT.LeftPauldron,
        types.Actor.EQUIPMENT_SLOT.RightPauldron,
        types.Actor.EQUIPMENT_SLOT.LeftGauntlet,
        types.Actor.EQUIPMENT_SLOT.RightGauntlet,
    },
    legs  = {
        types.Actor.EQUIPMENT_SLOT.Greaves,
        types.Actor.EQUIPMENT_SLOT.Boots,
    },
}

local ARM_SLOT_WEIGHTS = {
    [types.Actor.EQUIPMENT_SLOT.RightPauldron] = 2.0,
    [types.Actor.EQUIPMENT_SLOT.RightGauntlet] = 2.0,
    [types.Actor.EQUIPMENT_SLOT.LeftPauldron]  = 1.0,
    [types.Actor.EQUIPMENT_SLOT.LeftGauntlet]  = 1.0,
}

local SLOT_REF_WEIGHT = {
    [types.Actor.EQUIPMENT_SLOT.Helmet]        = 5.0,
    [types.Actor.EQUIPMENT_SLOT.Cuirass]       = 30.0,
    [types.Actor.EQUIPMENT_SLOT.LeftPauldron]  = 10.0,
    [types.Actor.EQUIPMENT_SLOT.RightPauldron] = 10.0,
    [types.Actor.EQUIPMENT_SLOT.LeftGauntlet]  = 5.0,
    [types.Actor.EQUIPMENT_SLOT.RightGauntlet] = 5.0,
    [types.Actor.EQUIPMENT_SLOT.Greaves]       = 15.0,
    [types.Actor.EQUIPMENT_SLOT.Boots]         = 20.0,
    [types.Actor.EQUIPMENT_SLOT.CarriedLeft] = 10.0,
}

-- NPC Debuff State
local headDebuffTimer = 0
local appliedHeadIntDmg = 0
local headLockoutSwings = 0
local weakpointTimestamps = {}
local lastWeakpointRealTime = -999

local function notifyPlayer(attack, msg)
    if attack.attacker and types.Player.objectIsInstance(attack.attacker) then
        attack.attacker:sendEvent('BodyWeakpoints_Notify', { msg = msg })
    end
end

local pm_cachedActorHeight = nil

local function getSkillValue(stat)
    if not stat then return 30 end
    return stat.modified or ((stat.base or 0) + (stat.modifier or 0))
end

local function getArmorSkillForPiece(record, slot)
    if not types.NPC.objectIsInstance(self) then
        return 30
    end
    local refWeight = SLOT_REF_WEIGHT[slot] or 10.0
    local lightMax = (core.getGMST('fLightMaxMod') or 0.6) * refWeight
    local medMax = (core.getGMST('fMedMaxMod') or 0.9) * refWeight

    if record.weight == 0 then
        return getSkillValue((types.NPC.objectIsInstance(self) and types.NPC.stats.skills.unarmored(self) or nil))
    elseif record.weight <= lightMax then
        return getSkillValue((types.NPC.objectIsInstance(self) and types.NPC.stats.skills.lightarmor(self) or nil))
    elseif record.weight <= medMax then
        return getSkillValue((types.NPC.objectIsInstance(self) and types.NPC.stats.skills.mediumarmor(self) or nil))
    else
        return getSkillValue((types.NPC.objectIsInstance(self) and types.NPC.stats.skills.heavyarmor(self) or nil))
    end
end

local function getUnarmoredZoneAR()
    if not types.NPC.objectIsInstance(self) then
        return 0
    end
    local unarmored = getSkillValue((types.NPC.objectIsInstance(self) and types.NPC.stats.skills.unarmored(self) or nil))
    if unarmored < 25 then
        return 0
    end
    local base1 = core.getGMST('fUnarmoredBase1') or 0.1
    local base2 = core.getGMST('fUnarmoredBase2') or 0.065
    return base1 * base2 * unarmored * unarmored
end

local function getZoneEffectiveAR(zone)
    local slots = ZONE_SLOTS[zone]
    if not slots then return 0 end

    local equip = types.Actor.getEquipment(self)
    local totalAR = 0
    local totalWeight = 0

    for _, slot in ipairs(slots) do
        local item = equip[slot]
        if item and types.Armor.objectIsInstance(item) then
            local rec = types.Armor.record(item)
            local skill = getArmorSkillForPiece(rec, slot)
            local pieceAR = rec.baseArmor * (skill / 30.0)
            local w = (zone == 'arm' and ARM_SLOT_WEIGHTS[slot]) or 1.0
            totalAR = totalAR + (pieceAR * w)
            totalWeight = totalWeight + w
        end
    end

    if totalWeight == 0 then return getUnarmoredZoneAR() end
    return totalAR / totalWeight
end

local function rollSlotArmorBlock(slotAR)
    if slotAR <= 0 then return false end
    local blockChance = math.min(SLOT_AR_MAX_BLOCK, math.floor(slotAR * SLOT_AR_BLOCK_MULT))
    return math.random(1, 100) <= blockChance
end

local function canTriggerWeakpointProc()
    local now = core.getRealTime()
    if (now - lastWeakpointRealTime) < WEAKPOINT_COOLDOWN then
        return false
    end
    local valid = {}
    for _, t in ipairs(weakpointTimestamps) do
        if (now - t) <= 60.0 then
            table.insert(valid, t)
        end
    end
    weakpointTimestamps = valid
    return #weakpointTimestamps < MAX_WEAKPOINTS_PER_MIN
end

local function recordWeakpointProc()
    local now = core.getRealTime()
    lastWeakpointRealTime = now
    table.insert(weakpointTimestamps, now)
end

local function applyHeadDebuff(duration)
    local intStat = types.Actor.stats.attributes.intelligence(self)

    if appliedHeadIntDmg < HEAD_INT_PENALTY then
        local addInt = math.min(HEAD_INT_PENALTY - appliedHeadIntDmg, math.max(0, intStat.base - intStat.damage))
        if addInt > 0 then
            intStat.damage = intStat.damage + addInt
            appliedHeadIntDmg = appliedHeadIntDmg + addInt
        end
    end

    headDebuffTimer = duration or HEAD_DEBUFF_DURATION
    core.sendGlobalEvent('BodyWeakpoints_RequestHeadWeakness', { target = self.object })
end

local function clearHeadDebuff()
    if appliedHeadIntDmg > 0 then
        local intStat = types.Actor.stats.attributes.intelligence(self)
        intStat.damage = math.max(0, intStat.damage - appliedHeadIntDmg)
        appliedHeadIntDmg = 0
    end
    headDebuffTimer = 0
end

local pm_droppedWeapon = nil
local pm_disarmRecoverTimer = 0
local pm_redrawWeaponTimer = 0
local pm_lastBackupCheck = -10
local OFFENSIVE_NPC_EFFECTS = {
    [core.magic.EFFECT_TYPE.FireDamage] = true, [core.magic.EFFECT_TYPE.FrostDamage] = true,
    [core.magic.EFFECT_TYPE.ShockDamage] = true, [core.magic.EFFECT_TYPE.Poison] = true,
    [core.magic.EFFECT_TYPE.SunDamage] = true, [core.magic.EFFECT_TYPE.DamageHealth] = true,
    [core.magic.EFFECT_TYPE.AbsorbHealth] = true, [core.magic.EFFECT_TYPE.DamageFatigue] = true,
    [core.magic.EFFECT_TYPE.DrainHealth] = true, [core.magic.EFFECT_TYPE.DrainFatigue] = true,
    [core.magic.EFFECT_TYPE.Burden] = true, [core.magic.EFFECT_TYPE.Paralyze] = true,
    [core.magic.EFFECT_TYPE.Blind] = true, [core.magic.EFFECT_TYPE.Silence] = true,
    [core.magic.EFFECT_TYPE.WeaknessToFire] = true, [core.magic.EFFECT_TYPE.WeaknessToFrost] = true,
    [core.magic.EFFECT_TYPE.WeaknessToShock] = true, [core.magic.EFFECT_TYPE.WeaknessToMagicka] = true,
}
local function pm_findCastableOffensiveSpell(maxCost)
    local bestSpell = nil
    pcall(function()
        local spList = types.Actor.spells(self)
        for i = 1, #spList do
            local spRec = spList[i]
            if spRec.type == core.magic.SPELL_TYPE.Spell and (spRec.cost or 0) > 0 and (spRec.cost or 0) <= maxCost and spRec.effects then
                local eff = spRec.effects[1]
                if eff and (eff.range == core.magic.RANGE.Target or eff.range == core.magic.RANGE.Touch) and OFFENSIVE_NPC_EFFECTS[eff.id] then
                    bestSpell = spRec; break
                end
            end
        end
    end)
    return bestSpell
end
local function pm_tryEquipBackupWeapon()
    local now = core.getSimulationTime()
    if (now - pm_lastBackupCheck) < 1.5 then return false end
    pm_lastBackupCheck = now
    local equipped = false
    pcall(function()
        for _, item in ipairs(types.Actor.inventory(self):getAll(types.Weapon)) do
            if item and item:isValid() then
                local wRec = types.Weapon.record(item)
                if wRec and wRec.type ~= types.Weapon.TYPE.MarksmanBow and wRec.type ~= types.Weapon.TYPE.MarksmanCrossbow and wRec.type ~= types.Weapon.TYPE.MarksmanThrown then
                    local eq = types.Actor.getEquipment(self)
                    eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] = item
                    types.Actor.setEquipment(self, eq)
                    pm_redrawWeaponTimer = 0.15
                    equipped = true; break
                end
            end
        end
    end)
    return equipped
end
local function tryDisarm()
    local equip = types.Actor.getEquipment(self)
    local weapon = equip[types.Actor.EQUIPMENT_SLOT.CarriedRight]
    if not weapon or not types.Weapon.objectIsInstance(weapon) then
        return false
    end
    core.sendGlobalEvent('BodyWeakpoints_Disarm', {
        target = self.object,
        weapon = weapon,
    })
    return true
end

local function pm_getNpcCompactBounds(actor)
    local bbox = actor:getBoundingBox()
    local s = math.max(0.1, actor.scale or 1)
    if bbox and bbox.halfSize and bbox.halfSize.z > 0 then
        local hx = math.max(4.0, bbox.halfSize.x)
        local hy = math.max(4.0, bbox.halfSize.y)
        local hz = math.max(6.0, bbox.halfSize.z)
        return hx, hy, hz * 2.0
    end
    return 18.0 * s, 18.0 * s, 124.0 * s
end

local function pm_intersectRayAABB(origin, dir, bMin, bMax)
    local tMin, tMax = 0.0, 1e9
    local axes = {
        { origin.x, dir.x, bMin.x, bMax.x },
        { origin.y, dir.y, bMin.y, bMax.y },
        { origin.z, dir.z, bMin.z, bMax.z },
    }
    for _, ax in ipairs(axes) do
        local o, d, mn, mx = ax[1], ax[2], ax[3], ax[4]
        if math.abs(d) < 1e-6 then
            if o < mn or o > mx then return nil end
        else
            local invD = 1.0 / d
            local t1 = (mn - o) * invD
            local t2 = (mx - o) * invD
            if t1 > t2 then t1, t2 = t2, t1 end
            if t1 > tMin then tMin = t1 end
            if t2 < tMax then tMax = t2 end
            if tMin > tMax then return nil end
        end
    end
    return origin + (dir * tMin)
end

local function resolveBodyZone(attack)
    local hx, hy, height = pm_getNpcCompactBounds(self)
    local halfWidth = math.max(hx, hy)
    local isQuadruped = (halfWidth > height * 0.80)
    local yaw = self.rotation:getYaw()
    local fwdVec = util.vector3(math.sin(yaw), math.cos(yaw), 0)
    local rightVec = util.vector3(math.cos(yaw), -math.sin(yaw), 0)

    local hitOffset = nil
    if attack and attack.hitPos then
        hitOffset = attack.hitPos - self.position
    else
        local atk = attack and attack.attacker or nil
        if atk and atk:isValid() then
            local _, _, atkHeight = pm_getNpcCompactBounds(atk)
            local eyePos = atk.position + util.vector3(0, 0, atkHeight * 0.88)
            local atkYaw = atk.rotation:getYaw()
            local pitch = atk.rotation:getPitch()
            local cp = math.cos(pitch)
            local aimDir = util.vector3(math.sin(atkYaw) * cp, math.cos(atkYaw) * cp, -math.sin(pitch))

            local dx = self.position.x - atk.position.x
            local dy = self.position.y - atk.position.y
            local centerDist = math.sqrt(dx * dx + dy * dy)
            local rayLen = centerDist + halfWidth + 48.0

            local okRay, ray = pcall(nearby.castRay, eyePos, eyePos + (aimDir * rayLen), { ignore = atk })
            if okRay and ray and ray.hit and ray.hitObject and ray.hitObject.id == self.id and ray.hitPos then
                hitOffset = ray.hitPos - self.position
            else
                local bMin = util.vector3(self.position.x - hx, self.position.y - hy, self.position.z)
                local bMax = util.vector3(self.position.x + hx, self.position.y + hy, self.position.z + height)
                local boxHit = pm_intersectRayAABB(eyePos, aimDir, bMin, bMax)
                if boxHit then
                    hitOffset = boxHit - self.position
                else
                    local surfDist = math.max(1.0, centerDist - (halfWidth * 0.65))
                    local impactZ = eyePos.z - (math.tan(pitch) * surfDist)
                    local projX = atk.position.x + (math.sin(atkYaw) * surfDist) - self.position.x
                    local projY = atk.position.y + (math.cos(atkYaw) * surfDist) - self.position.y
                    hitOffset = util.vector3(projX, projY, impactZ - self.position.z)
                end
            end
        end
    end

    if hitOffset then
        local zRatio = math.max(0.0, math.min(1.0, hitOffset.z / math.max(1.0, height)))
        if attack.attacker and attack.attacker:isValid() then
            local atkIsAir = (types.Actor.isOnGround and not types.Actor.isOnGround(attack.attacker))
            local atkElev = (attack.attacker.position.z - self.position.z)
            if atkIsAir or atkElev >= 36.0 then
                zRatio = math.min(1.0, zRatio + (atkIsAir and 0.14 or 0.09))
            end
        end
        local signedLateral = rightVec:dot(hitOffset)
        local lateralDist = math.abs(signedLateral)
        local forwardDist = fwdVec:dot(hitOffset)
        local armSide = (signedLateral < 0) and 'leftarm' or 'rightarm'

        local isFlyer = (hx > hy * 1.55)
        if isFlyer then
            if zRatio >= 0.76 and forwardDist >= (hy * 0.35) then
                return 'head', 'head'
            elseif lateralDist >= (hx * 0.25) then
                return 'arm', armSide
            elseif zRatio < 0.56 then
                return 'legs', 'legs'
            end
            return 'torso', 'torso'
        elseif isQuadruped then
            if zRatio < 0.42 then
                return 'legs', 'legs'
            elseif forwardDist >= (halfWidth * 0.55) and zRatio >= 0.79 then
                return 'head', 'head'
            elseif zRatio >= 0.45 and zRatio <= 0.74 and lateralDist >= (halfWidth * 0.68) then
                return 'arm', armSide
            end
            return 'torso', 'torso'
        else
            local headThresh = (height > 130.0) and 0.81 or 0.84
            if zRatio >= headThresh then
                return 'head', 'head'
            elseif zRatio < 0.35 then
                return 'legs', 'legs'
            elseif zRatio >= 0.36 and zRatio <= 0.83 and lateralDist >= (halfWidth * 0.56) then
                return 'arm', armSide
            end
            return 'torso', 'torso'
        end
    end

    return 'torso', 'torso'
end

local function pm_applyNpcFootworkExposure(attack)
    if not attack or not attack.attacker or not attack.attacker:isValid() then return end
    local moveY = (self.controls and self.controls.movement) or 0
    if moveY < -0.15 then
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 10
    end
    local dx = attack.attacker.position.x - self.position.x
    local dy = attack.attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist > 0 then
        local yaw = self.rotation:getYaw()
        local fwdDot = (math.sin(yaw) * (dx / dist)) + (math.cos(yaw) * (dy / dist))
        if fwdDot < 0.25 then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + 14
        end
    end
end
local function getEquippedShieldAR()
    local leftItem = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
    if not leftItem or not leftItem:isValid() or not types.Armor.objectIsInstance(leftItem) then return 0 end
    local rec = types.Armor.record(leftItem)
    if not rec or rec.type ~= types.Armor.TYPE.Shield then return 0 end
    local baseAR = rec.baseArmor or 0
    if baseAR <= 0 then return 0 end
    local itemData = types.Item.itemData(leftItem)
    local condRatio = 1.0
    if itemData and itemData.condition and rec.health and rec.health > 0 then
        condRatio = math.max(0.0, math.min(1.0, itemData.condition / rec.health))
    end
    return baseAR * condRatio
end

local function onHit(attack)
    if not attack or attack.successful == false then return end
    if pm_npcBetaFlags.masterModEnabled == false then return end
    if not attack.attacker or not types.Player.objectIsInstance(attack.attacker) then
        return
    end
    if not attack.damage then
        return
    end

    if (pm_npcBetaFlags.enableSmartAI ~= false) and self.controls and (self.controls.use or 0) > 0 and (attack.damage.health or 0) > 0 then
        self.controls.use = 0
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 14
        pm_hesitateTimer = math.max(pm_hesitateTimer or 0, 0.75)
        notifyPlayer(attack, 'Counter-Swing! Interrupted enemy windup!')
    end
    local isMagicHit = (attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Magic)
    if isMagicHit then
        if (attack.damage.health or 0) <= 0 then
            return
        end
        local mZone = resolveBodyZone(attack)
        if headLockoutSwings > 0 then
            headLockoutSwings = headLockoutSwings - 1
            if mZone == 'head' then mZone = 'torso' end
        end
        if mZone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
            headLockoutSwings = HEAD_SWING_LOCKOUT
            attack.damage.health = attack.damage.health * HEAD_DMG_MULT
            if canTriggerWeakpointProc() and math.random(1, 100) <= (PROC_CHANCE.head or 35) then
                recordWeakpointProc()
                applyHeadDebuff(HEAD_DEBUFF_DURATION)
                notifyPlayer(attack, 'Spell Headshot - Enemy Dazed (2s)!')
            else
                notifyPlayer(attack, 'Spell Headshot!')
            end
        end
        return
    end

    pm_applyNpcFootworkExposure(attack)
    local zone, subZone = resolveBodyZone(attack)

    -- Exposed-Leg & Jump-Slash Top-of-Head Shield Bypass (for ranged arrows/bolts, slashes, and stabs)
    if (attack.damage.health or 0) <= 0 then
        if (I and (I.NGarde ~= nil or I.ngarde ~= nil))
           or (core.contentFiles and (core.contentFiles.has('ngarde.omwscripts') or core.contentFiles.has('NGarde.omwscripts') or core.contentFiles.has('ngarde.esp') or core.contentFiles.has('NGarde.esp'))) then
            return
        end
        local eqSh = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
        local hasSh = eqSh and eqSh:isValid() and types.Armor.objectIsInstance(eqSh) and (types.Armor.record(eqSh).type == types.Armor.TYPE.Shield)
        if hasSh then
            local atkPitch = (attack.attacker and attack.attacker.rotation) and attack.attacker.rotation:getPitch() or 0
            local zDiff = ((attack.attacker and attack.attacker.position and attack.attacker.position.z) or 0) - (self.position.z or 0)
            local hitExposedLegs = (zone == 'legs') or (atkPitch > 0.18)
            local hitJumpHead = (zone == 'head') and (zDiff >= 16 or atkPitch < -0.22)
            if hitExposedLegs or hitJumpHead then
                local baseRestore = 10
                if attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
                    local wRec = types.Weapon.record(attack.weapon)
                    if wRec then
                        baseRestore = math.max(5, math.floor(((wRec.slashMaxDamage or 10) + (wRec.chopMaxDamage or 10) + (wRec.thrustMaxDamage or 10)) / 3.5))
                    end
                end
                attack.damage.health = baseRestore
                if hitExposedLegs then
                    zone = 'legs'
                    subZone = 'legs'
                else
                    zone = 'head'
                    subZone = 'head'
                end
            else
                return
            end
        else
            return
        end
    end

    if headLockoutSwings > 0 then
        headLockoutSwings = headLockoutSwings - 1
        if zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
            zone = 'torso'
            subZone = 'torso'
        end
    end

    local slotAR = getZoneEffectiveAR(subZone or zone)

    if zone == 'arm' then
        attack.damage.health = attack.damage.health * ARM_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + ARM_FATIGUE_BONUS
    elseif zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
        headLockoutSwings = HEAD_SWING_LOCKOUT
        attack.damage.health = attack.damage.health * HEAD_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + HEAD_FATIGUE_BONUS
    elseif zone == 'legs' then
        attack.damage.health = attack.damage.health * LEGS_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + LEGS_FATIGUE_BONUS
    end

    local atkWeapon = attack.weapon or (attack.attacker and types.Actor.getEquipment(attack.attacker, types.Actor.EQUIPMENT_SLOT.CarriedRight))
    if isStaffWeapon(atkWeapon) then
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 12
    end

    local dentKey = (zone == 'arm') and (subZone or 'rightarm') or zone
    local activeDent = pm_zoneDents[dentKey] or 0
    local effectiveSlotAR = math.max(0, slotAR - activeDent)
    if slotAR >= 15 then
        local maxDent = slotAR * 0.50
        local dentGain = math.max(2, math.floor((attack.damage.health or 8) * 0.25))
        pm_zoneDents[dentKey] = math.min(maxDent, activeDent + dentGain)
    end
    local arMitigation = effectiveSlotAR * SLOT_AR_DMG_REDUCTION
    if isSpearWeapon(atkWeapon) then
        local shieldAR = getEquippedShieldAR()
        local effectiveTargetAR = math.max(slotAR, shieldAR)
        if effectiveTargetAR > 0 then
            local penMult = 1.0
            if effectiveTargetAR >= 50 then
                penMult = 0.65 -- 35% bypass vs Heavy/Plate or high Unarmored/Shield
            elseif effectiveTargetAR >= 25 then
                penMult = 0.75 -- 25% bypass vs Medium armor/shield/Unarmored
            else
                penMult = 0.85 -- 15% bypass vs Light/partial armor/shield/Unarmored
            end
            if slotAR > 0 then
                arMitigation = arMitigation * penMult
            end
            if shieldAR > 0 and slotAR < 50 then
                local shieldPenMult = (shieldAR >= 50 and 0.65) or (shieldAR >= 25 and 0.75) or 0.85
                local shieldPierceBonus = math.min(3.0, math.max(1.0, (shieldAR * SLOT_AR_DMG_REDUCTION) * (1.0 - shieldPenMult)))
                attack.damage.health = attack.damage.health + shieldPierceBonus
            end
        end
    end
        if zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
        -- Helmet Headshot-Reduction mitigates bonus headshot damage without double-multiplying base HEAD_DMG_MULT
        local helmRed = math.min(0.60, (effectiveSlotAR or 0) * 0.0075)
        local hsMit = 1.0 - (0.30 * helmRed)
        attack.damage.health = math.max(1.0, (attack.damage.health or 1.0) * hsMit)
    end
    if (penFrac or 0) > 0 then arMitigation = arMitigation * (1.0 - penFrac) end
    if arMitigation > 0 then
        attack.damage.health = math.max(1.0, attack.damage.health - arMitigation)
    end

    if zone == 'torso' then
        return
    end

    local chance = PROC_CHANCE[zone] or 0
    if zone == 'arm' then
        chance = (subZone == 'rightarm') and 22 or 14
        local defLvl = (types.Actor.stats.level and types.Actor.stats.level(self).current) or 1
        local atkLvl = (attack.attacker and types.Actor.stats.level and types.Actor.stats.level(attack.attacker).current) or defLvl
        chance = chance + ((atkLvl - defLvl) * 2.5)
        local defStr = (types.Actor.stats.attributes and types.Actor.stats.attributes.strength(self).modified) or 50
        local defAgi = (types.Actor.stats.attributes and types.Actor.stats.attributes.agility(self).modified) or 50
        local atkStr = (attack.attacker and types.Actor.stats.attributes and types.Actor.stats.attributes.strength(attack.attacker).modified) or 50
        local atkAgi = (attack.attacker and types.Actor.stats.attributes and types.Actor.stats.attributes.agility(attack.attacker).modified) or 50
        chance = chance + (((atkStr + atkAgi) - (defStr + defAgi)) * 0.15)
        local fatArm = types.Actor.stats.dynamic.fatigue(self)
        if fatArm and fatArm.base > 0 and (fatArm.current / fatArm.base) < 0.35 then
            chance = chance + 10.5
        end
        chance = math.max(3, math.min(36, math.floor(chance)))
    end
    if not canTriggerWeakpointProc() or math.random(1, 100) > chance then
        if zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
            notifyPlayer(attack, 'Enemy Head Hit!')
        elseif zone == 'arm' then
            notifyPlayer(attack, (subZone == 'leftarm') and 'Enemy Left Arm Hit!' or 'Enemy Right Arm Hit!')
        elseif zone == 'legs' then
            notifyPlayer(attack, 'Enemy Leg Hit!')
        end
        return
    end

    if rollSlotArmorBlock(slotAR) then
        if zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
            notifyPlayer(attack, 'Enemy Helmet deflected your concussion!')
        elseif zone == 'arm' then
            notifyPlayer(attack, (subZone == 'leftarm') and 'Enemy Left Pauldron/Gauntlet deflected disarm!' or 'Enemy Right Pauldron/Gauntlet deflected disarm!')
        elseif zone == 'legs' then
            notifyPlayer(attack, 'Enemy Leg Armor absorbed the blow!')
        end
        return
    end

    recordWeakpointProc()

    if zone == 'arm' then
        local fatArm = types.Actor.stats.dynamic.fatigue(self)
        local guardCrushed = fatArm and (fatArm.current <= 0)
        if guardCrushed and tryDisarm() then
            notifyPlayer(attack, 'Guard Broken - Disarmed enemy weapon!')
        elseif tryDisarm() then
            notifyPlayer(attack, 'Disarmed enemy weapon!')
        else
            notifyPlayer(attack, (subZone == 'leftarm') and 'Enemy Left Arm Hit!' or 'Enemy Right Arm Hit!')
        end
    elseif zone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
        applyHeadDebuff(HEAD_DEBUFF_DURATION)
        notifyPlayer(attack, 'Headshot - Enemy Dazed (2s)!')
    elseif zone == 'legs' then
        core.sendGlobalEvent('BodyWeakpoints_RequestBurden', { target = self.object })
        notifyPlayer(attack, 'Leg Hit - Enemy Rooted (5s)!')
    end
end

I.Combat.addOnHitHandler(onHit)




-- NPC Directional Swing AI Helpers
local function isUsingMelee()
    if types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then
        return false
    end
    local equip = types.Actor.getEquipment(self)
    local weapon = equip[types.Actor.EQUIPMENT_SLOT.CarriedRight]
    if not weapon then
        return true
    end
    if types.Weapon.objectIsInstance(weapon) then
        return not RANGED_TYPES[types.Weapon.record(weapon).type]
    end
    return false
end

local function hasNearbyPlayer()
    local list = nearby.players or nearby.actors
    local sp = self.position
    local sx, sy, sz = sp.x, sp.y, sp.z
    for _, actor in ipairs(list) do
        if types.Player.objectIsInstance(actor) then
            local ap = actor.position
            local dx, dy, dz = ap.x - sx, ap.y - sy, ap.z - sz
            if math.abs(dx) <= 260 and math.abs(dy) <= 260 and math.abs(dz) <= 260 and ((dx * dx + dy * dy + dz * dz) <= 67600) then
                return true
            end
        end
    end
    return false
end

local function rollAimTarget()
    local roll = math.random(1, 100)
    if roll <= AIM_ROLL_CHEST_MAX then
        return nil
    elseif roll <= AIM_ROLL_HEAD_MAX then
        return 'chop'
    elseif roll <= AIM_ROLL_ARMS_MAX then
        return 'slash'
    end
    return 'thrust'
end

local pm_cachedAiIface = nil
local pm_roleCached = false
local pm_cachedIsHealer = false
local pm_cachedIsCaster = false
local pm_cachedClsLower = ''

local function pm_updateSquadTactics()
    pm_squadMove = 0
    pm_squadSide = 0
    pm_squadSprint = false
    pm_retreatYaw = nil
    pm_isBacklineHealer = false
    pm_isBacklineCaster = false
    desiredDirection = nil
    if pm_npcBetaFlags.enableSmartAI == false then
        return
    end

    if not pm_cachedAiIface then
        local okAi, aiMod = pcall(require, 'openmw.interfaces')
        pm_cachedAiIface = (okAi and aiMod and aiMod.AI) or false
    end
    local aiIface = pm_cachedAiIface
    if not aiIface or not aiIface.getActiveTarget then return end
    local combatTarget = aiIface.getActiveTarget('Combat')
    if not combatTarget or not combatTarget:isValid() or not types.Player.objectIsInstance(combatTarget) then
        return
    end

    local sp = self.position
    local playerObj = combatTarget

    local pp = playerObj.position
    local pdx, pdy, pdz = pp.x - sp.x, pp.y - sp.y, pp.z - sp.z
    local pDistSq = pdx * pdx + pdy * pdy + pdz * pdz
    if pDistSq <= 67600 and math.abs(pdz) <= 260 then
        desiredDirection = rollAimTarget()
    end
    if pDistSq > 202500 then return end

    if not pm_roleCached then
        pm_roleCached = true
        if types.NPC.objectIsInstance(self) then
            local rec = types.NPC.record(self)
            pm_cachedClsLower = string.lower((rec and rec.class) or '')
            local cls = pm_cachedClsLower
            local isGuardClass = (string.find(cls, 'guard', 1, true) ~= nil or string.find(cls, 'ordinator', 1, true) ~= nil or cls == 'warrior' or cls == 'knight' or cls == 'crusader' or cls == 'barbarian' or cls == 'scout' or cls == 'archer')
            if not isGuardClass then
                pm_cachedIsHealer = (string.find(cls, 'healer', 1, true) ~= nil or cls == 'priest' or cls == 'monk' or cls == 'pilgrim' or cls == 'savant' or cls == 'cleric')
                if not pm_cachedIsHealer then
                    local spList = types.Actor.spells(self)
                    for i = 1, #spList do
                        local spRec = spList[i]
                        if spRec.type == core.magic.SPELL_TYPE.Spell and spRec.effects then
                            for _, eff in ipairs(spRec.effects) do
                                if eff.id == core.magic.EFFECT_TYPE.RestoreHealth then
                                    pm_cachedIsHealer = true
                                    break
                                end
                            end
                        end
                        if pm_cachedIsHealer then break end
                    end
                end
                pm_cachedIsCaster = (not pm_cachedIsHealer) and (cls == 'mage' or cls == 'sorcerer' or cls == 'warlock' or cls == 'witch' or cls == 'necromancer' or cls == 'enchanter' or cls == 'witchhunter')
            end
        end
    end

    local clsLower = pm_cachedClsLower
    local eqLeft = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
    local eqRight = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
    local hasFrontlineGear = (eqLeft and eqLeft:isValid() and types.Armor.objectIsInstance(eqLeft) and types.Armor.record(eqLeft).type == types.Armor.TYPE.Shield)
        or (eqRight and eqRight:isValid() and types.Weapon.objectIsInstance(eqRight))
    local isHealerRole = (not hasFrontlineGear) and pm_cachedIsHealer
    local isCasterRole = (not hasFrontlineGear) and pm_cachedIsCaster
    local pDist = math.sqrt(pDistSq)
    local myAngle = math.atan2(sp.x - pp.x, sp.y - pp.y)
    local leftCrowded, rightCrowded, frontBlocked = false, false, false
    local injuredAllies = {}
    local livingAllies = 0
    local hasAlliedBackline = (isHealerRole or isCasterRole)
    local backlineThreatened = false
    local nearestFrontAllyPos = nil
    local nearestFrontDistSq = 9999999

    local allActors = nearby.actors
    for _, ally in ipairs(allActors) do
        if ally.id ~= self.id and ally.id ~= playerObj.id and ally:isValid() and not types.Actor.isDead(ally) and types.Actor.getStance(ally) ~= types.Actor.STANCE.Nothing then
            local ap = ally.position
            local adx, ady = ap.x - sp.x, ap.y - sp.y
            local allyDistToMeSq = adx * adx + ady * ady
            if allyDistToMeSq <= 202500 then
                livingAllies = livingAllies + 1
                local allyIsBackline = false
                if types.NPC.objectIsInstance(ally) then
                    local aRec = types.NPC.record(ally)
                    local aCls = string.lower((aRec and aRec.class) or '')
                    if string.find(aCls, 'healer', 1, true) ~= nil or aCls == 'priest' or aCls == 'monk' or aCls == 'pilgrim' or aCls == 'savant' or aCls == 'cleric' or aCls == 'mage' or aCls == 'sorcerer' or aCls == 'warlock' or aCls == 'witch' or aCls == 'necromancer' or aCls == 'enchanter' then
                        allyIsBackline = true
                        hasAlliedBackline = true
                    end
                end
                local allyToPlayerSq = (ap.x - pp.x)^2 + (ap.y - pp.y)^2
                if allyIsBackline and allyToPlayerSq < 67600 then
                    backlineThreatened = true
                end
                if not allyIsBackline and allyDistToMeSq < nearestFrontDistSq then
                    nearestFrontDistSq = allyDistToMeSq
                    nearestFrontAllyPos = ap
                end
                local aHp = types.Actor.stats.dynamic.health(ally)
                if aHp and aHp.base > 0 and (aHp.current / aHp.base) < 0.88 then
                    injuredAllies[#injuredAllies + 1] = ally
                end
                local allyAngle = math.atan2(ap.x - pp.x, ap.y - pp.y)
                local diff = allyAngle - myAngle
                while diff > math.pi do diff = diff - (2 * math.pi) end
                while diff < -math.pi do diff = diff + (2 * math.pi) end
                if math.abs(diff) < 0.55 then
                    if allyToPlayerSq < pDistSq then frontBlocked = true end
                    if diff > 0 then rightCrowded = true else leftCrowded = true end
                end
            end
        end
    end

    local myHp = types.Actor.stats.dynamic.health(self)
    if myHp and myHp.base > 0 and (myHp.current / myHp.base) < 0.88 then
        injuredAllies[#injuredAllies + 1] = self.object
    end

    local mag = types.Actor.stats.dynamic.magicka(self)
    local hasMana = mag and (mag.current >= 15)


    if isHealerRole then
        pm_isBacklineHealer = true
        pcall(types.Actor.setStance, self, types.Actor.STANCE.Spell)
        if not pm_healerSpellChecked then
            pm_healerSpellChecked = true
            pcall(function()
                local spList = types.Actor.spells(self)
                for i = 1, #spList do
                    local spRec = spList[i]
                    if spRec.type == core.magic.SPELL_TYPE.Spell and (spRec.cost or 0) > 0 and spRec.effects then
                        for _, eff in ipairs(spRec.effects) do
                            if eff.id == core.magic.EFFECT_TYPE.RestoreHealth then
                                types.Actor.setSelectedSpell(self, spRec)
                                pm_healerHasSpell = true
                                break
                            end
                        end
                    end
                    if pm_healerHasSpell then break end
                end
            end)
        end
        if pm_healerHasSpell then
            if pDist < 280 then
                pm_isRetreating = true
            elseif pDist > 380 then
                pm_isRetreating = false
                pm_retreatYaw = nil
            end
            if pm_isRetreating then
                pm_retreatYaw = math.atan2(sp.x - pp.x, sp.y - pp.y)
            elseif pDist > 520 then
                pm_squadMove = 1
            end
        else
            pm_isRetreating = false
            pm_retreatYaw = nil
        end
        local desiredSide = leftCrowded and 1 or (rightCrowded and -1 or 0)
        if desiredSide ~= pm_strafeDir and pm_strafeHoldTimer <= 0 then
            pm_strafeDir = desiredSide
            pm_strafeHoldTimer = 0.65
        end
        pm_squadSide = pm_strafeDir

        local nowSim = core.getSimulationTime()
        if not pm_isRetreating and #injuredAllies > 0 and mag and mag.current >= 12 and (nowSim - (pm_lastGroupHealTime or -10)) >= 2.0 then
            pm_lastGroupHealTime = nowSim
            pm_healerChannelTimer = 0.75
            mag.current = math.max(0, mag.current - 12)
            pcall(core.sound.playSound3d, 'restoration hit', self, { volume = 0.95, pitch = 1.0 })
            for _, targetAlly in ipairs(injuredAllies) do
                if targetAlly.id ~= self.id then
                    targetAlly:sendEvent('PM_ReceiveGroupHeal', { amount = 26, healer = self.object })
                end
            end
        end
    elseif isCasterRole and (hasMana or livingAllies > 0) then
        local magPct = (mag and mag.base > 0) and (mag.current / mag.base) or 0
        if not hasMana then
            pm_isRecoveringMana = true
        elseif pm_isRecoveringMana and magPct >= 0.45 and mag.current >= 30 then
            pm_isRecoveringMana = false
            pm_isBacklineHealer = false
        end

        if pm_isRecoveringMana then
            pm_isBacklineHealer = true
            pm_isBacklineCaster = false
            pcall(types.Actor.setStance, self, types.Actor.STANCE.Spell)
            if pDist < 320 then
                pm_isRetreating = true
            elseif pDist > 420 then
                pm_isRetreating = false
                pm_retreatYaw = nil
            end
            if pm_isRetreating then
                pm_retreatYaw = math.atan2(sp.x - pp.x, sp.y - pp.y)
            elseif pDist > 540 then
                pm_squadMove = 1
            end
            local nowSim = core.getSimulationTime()
            if mag and mag.base > 0 and pm_casterChannelTimer <= 0 and (self.controls.use or 0) == 0 and (nowSim - (pm_lastManaTick or -10)) >= 2.0 then
                pm_lastManaTick = nowSim
                mag.current = math.min(mag.base, mag.current + 8)
            end
        else
            local validSpell = pm_findCastableOffensiveSpell(mag and mag.current or 0)
            if validSpell then
                pm_isBacklineHealer = false
                pm_isBacklineCaster = true
                pcall(types.Actor.setSelectedSpell, self, validSpell)
                if types.Actor.getStance(self) ~= types.Actor.STANCE.Spell then
                    pcall(types.Actor.setStance, self, types.Actor.STANCE.Spell)
                end
                if pDist < 260 then
                    pm_isRetreating = true
                elseif pDist > 350 then
                    pm_isRetreating = false
                    pm_retreatYaw = nil
                end
                if pm_isRetreating then
                    pm_retreatYaw = math.atan2(sp.x - pp.x, sp.y - pp.y)
                elseif pDist > 480 then
                    pm_squadMove = 1
                else
                    pm_squadMove = 0
                    local nowSim = core.getSimulationTime()
                    if pm_casterChannelTimer <= 0 and (nowSim - (pm_lastCasterVolley or -10)) >= 2.2 then
                        pm_lastCasterVolley = nowSim
                        pm_casterChannelTimer = 1.0
                    end
                end
                if pDist > 135 then
                    local desiredSide = leftCrowded and 1 or (rightCrowded and -1 or 0)
                    if desiredSide ~= pm_strafeDir and pm_strafeHoldTimer <= 0 then
                        pm_strafeDir = desiredSide
                        pm_strafeHoldTimer = 0.65
                    end
                    pm_squadSide = pm_strafeDir
                end
            else
                pm_isBacklineCaster = false
                pm_isRetreating = false
                pm_retreatYaw = nil
                -- leave current stance alone to avoid spell-hand flicker
            end
        end
    else
        pm_isRetreating = false
        pm_retreatYaw = nil
        local leftItem = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
        local hasShield = leftItem and leftItem:isValid() and types.Armor.objectIsInstance(leftItem) and types.Armor.record(leftItem).type == types.Armor.TYPE.Shield
        local isFlanker = (clsLower == 'thief' or clsLower == 'assassin' or clsLower == 'nightblade' or clsLower == 'acrobat' or clsLower == 'agent' or clsLower == 'rogue')
        local desiredSide = 0
        if isFlanker then
            if pDist > 135 then
                desiredSide = leftCrowded and 0.55 or (rightCrowded and -0.55 or (((math.floor(core.getSimulationTime() * 0.35) % 2) == 0) and 0.45 or -0.45))
            end
        elseif hasShield or hasAlliedBackline then
            if backlineThreatened then
                pm_squadSprint = true
                if pDist > 150 and frontBlocked then
                    desiredSide = leftCrowded and 0.55 or (rightCrowded and -0.55 or 0)
                end
            elseif pDist > 165 and frontBlocked then
                desiredSide = leftCrowded and 0.55 or (rightCrowded and -0.55 or 0)
            end
        end
        if desiredSide ~= pm_strafeDir and pm_strafeHoldTimer <= 0 then
            pm_strafeDir = desiredSide
            pm_strafeHoldTimer = 0.65
        end
        pm_squadSide = pm_strafeDir
    end
end

return {
    engineHandlers = {
        onUpdate = function(dt)
            if dt <= 0 or pm_npcBetaFlags.masterModEnabled == false then return end

            if pm_hesitateTimer > 0 then
                pm_hesitateTimer = math.max(0, pm_hesitateTimer - dt)
                self.controls.movement = -1
                self.controls.use = 0
                self.controls.sideMovement = 0
                self.controls.run = false
                return
            end

            if headDebuffTimer > 0 then
                headDebuffTimer = headDebuffTimer - dt
                self.controls.use = 0
                if headDebuffTimer <= 0 then
                    clearHeadDebuff()
                end
                return
            end

            if types.Actor.isDead(self) then return end

            timer = timer + dt
            if timer >= TARGET_INTERVAL then
                timer = 0
                pm_updateSquadTactics()
            end

            if pm_redrawWeaponTimer > 0 then
                pm_redrawWeaponTimer = math.max(0, pm_redrawWeaponTimer - dt)
                if pm_redrawWeaponTimer <= 0 and not pm_isBacklineHealer and not pm_isBacklineCaster and types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then
                    pcall(types.Actor.setStance, self, types.Actor.STANCE.Weapon)
                end
            end
            if pm_disarmRecoverTimer > 0 then pm_disarmRecoverTimer = math.max(0, pm_disarmRecoverTimer - dt) end
            local curRight = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
            if not curRight and not pm_isBacklineHealer and not pm_isBacklineCaster then
                if pm_droppedWeapon and pm_droppedWeapon:isValid() and pm_droppedWeapon.cell == self.cell and pm_disarmRecoverTimer <= 0 then
                    local wVec = pm_droppedWeapon.position - self.position
                    local wDist = wVec:length()
                    if wDist <= 115 then
                        core.sendGlobalEvent('BodyWeakpoints_PickupWeapon', { target = self.object, weapon = pm_droppedWeapon })
                        pm_redrawWeaponTimer = 0.15
                        pm_droppedWeapon = nil
                        pcall(types.Actor.setStance, self, types.Actor.STANCE.Weapon)
                        return
                    elseif wDist <= 460 then
                        local diffY = math.atan2(wVec.x, wVec.y) - self.rotation:getYaw()
                        while diffY > math.pi do diffY = diffY - (2 * math.pi) end
                        while diffY < -math.pi do diffY = diffY + (2 * math.pi) end
                        self.controls.yawChange = pm_scaledYawChange(math.atan2(wVec.x, wVec.y), self.rotation:getYaw(), 7.5, 10.0, dt)
                        self.controls.movement = 1; self.controls.sideMovement = 0; self.controls.run = true; self.controls.use = 0
                        return
                    else
                        pm_droppedWeapon = nil
                    end
                end
                if pm_disarmRecoverTimer > 0 or pm_droppedWeapon ~= nil then
                    if not pm_tryEquipBackupWeapon() then
                        local curStance = types.Actor.getStance(self)
                        if curStance ~= types.Actor.STANCE.Weapon and curStance ~= types.Actor.STANCE.Spell then
                            pcall(types.Actor.setStance, self, types.Actor.STANCE.Weapon)
                        end
                    end
                end
            end
            if pm_strafeHoldTimer > 0 then
                pm_strafeHoldTimer = math.max(0, pm_strafeHoldTimer - dt)
            end

            if pm_npcBetaFlags.enableSmartAI ~= false then
                if pm_isBacklineHealer and (pm_healerHasSpell or pm_isRecoveringMana) then
                    if types.Actor.getStance(self) ~= types.Actor.STANCE.Spell then
                        pcall(types.Actor.setStance, self, types.Actor.STANCE.Spell)
                    end
                    if pm_retreatYaw then
                        local diff = pm_retreatYaw - self.rotation:getYaw()
                        while diff > math.pi do diff = diff - (2 * math.pi) end
                        while diff < -math.pi do diff = diff + (2 * math.pi) end
                        self.controls.yawChange = pm_scaledYawChange(pm_retreatYaw, self.rotation:getYaw(), 6.0, 8.0, dt)
                        self.controls.movement = (math.abs(diff) > 1.2) and -0.65 or 0.78
                        self.controls.sideMovement = 0
                        self.controls.run = true
                        self.controls.use = 0
                    elseif pm_healerChannelTimer > 0 then
                        pm_healerChannelTimer = math.max(0, pm_healerChannelTimer - dt)
                        self.controls.movement = 0
                        self.controls.sideMovement = 0
                        if pm_healerHasSpell and pm_healerChannelTimer <= 0.25 then self.controls.use = 1 end
                    else
                        local blend = math.min(1, 8.0 * dt)
                        pm_smoothMove = pm_smoothMove + ((pm_squadMove or 0) - pm_smoothMove) * blend
                        pm_smoothSide = pm_smoothSide + (((pm_squadSide or 0) * 0.72) - pm_smoothSide) * blend
                        self.controls.movement = (math.abs(pm_smoothMove) > 0.05) and pm_smoothMove or 0
                        self.controls.sideMovement = (math.abs(pm_smoothSide) > 0.05) and pm_smoothSide or 0
                    end
                    return
                elseif pm_isBacklineCaster then
                    if pm_retreatYaw then
                        local diff = pm_retreatYaw - self.rotation:getYaw()
                        while diff > math.pi do diff = diff - (2 * math.pi) end
                        while diff < -math.pi do diff = diff + (2 * math.pi) end
                        self.controls.yawChange = pm_scaledYawChange(pm_retreatYaw, self.rotation:getYaw(), 6.0, 8.0, dt)
                        self.controls.movement = (math.abs(diff) > 1.2) and -0.65 or 0.78
                        self.controls.sideMovement = 0
                        self.controls.run = true
                        return
                    elseif pm_casterChannelTimer > 0 then
                        pm_casterChannelTimer = math.max(0, pm_casterChannelTimer - dt)
                        self.controls.movement = 0
                        self.controls.sideMovement = 0
                        if pm_casterChannelTimer <= 0.25 then self.controls.use = 1 end
                        return
                    else
                        local blend = math.min(1, 8.0 * dt)
                        pm_smoothMove = pm_smoothMove + ((pm_squadMove or 0) - pm_smoothMove) * blend
                        pm_smoothSide = pm_smoothSide + (((pm_squadSide or 0) * 0.72) - pm_smoothSide) * blend
                        self.controls.movement = (math.abs(pm_smoothMove) > 0.05) and pm_smoothMove or 0
                        self.controls.sideMovement = (math.abs(pm_smoothSide) > 0.05) and pm_smoothSide or 0
                        return
                    end
                end
            end

            if pm_npcBetaFlags.enableSmartAI == false or not isUsingMelee() then
                desiredDirection = nil
                pm_smoothSide = 0
                return
            end
            if desiredDirection and (self.controls.use or 0) > 0 then
                if desiredDirection == 'chop' then
                    self.controls.movement = 0
                    self.controls.sideMovement = 0
                elseif desiredDirection == 'slash' then
                    self.controls.sideMovement = 0.72
                elseif desiredDirection == 'thrust' then
                    self.controls.movement = 1
                    self.controls.sideMovement = 0
                end
            else
                local blend = math.min(1, 7.0 * dt)
                pm_smoothSide = pm_smoothSide + ((pm_squadSide or 0) - pm_smoothSide) * blend
                                    self.controls.sideMovement = (math.abs(pm_smoothSide) > 0.08) and pm_smoothSide or 0
            end
                        if pm_squadSprint and ((math.abs(self.controls.movement or 0) > 0.1) or (math.abs(self.controls.sideMovement or 0) > 0.1)) then
                self.controls.run = true
            end
        end,

        onInactive = clearHeadDebuff,
        onSave = function()
            clearHeadDebuff()
            return {
                zoneDents = pm_zoneDents,
                traumaTimers = pm_traumaTimers,
                isRecoveringMana = pm_isRecoveringMana,
                hesitateTimer = pm_hesitateTimer,
                betaFlags = pm_npcBetaFlags,
            }
        end,
        onLoad = function(data)
            pm_droppedWeapon = nil; pm_disarmRecoverTimer = 0
            pm_isRetreating = false; pm_strafeDir = 0; pm_strafeHoldTimer = 0
            pm_smoothMove = 0; pm_smoothSide = 0; pm_retreatYaw = nil
            pm_healerChannelTimer = 0; pm_casterChannelTimer = 0
            if not data then return end
            if data.zoneDents then pm_zoneDents = data.zoneDents end
            if data.traumaTimers then pm_traumaTimers = data.traumaTimers end
            if data.isRecoveringMana ~= nil then pm_isRecoveringMana = data.isRecoveringMana end
            if data.hesitateTimer then pm_hesitateTimer = data.hesitateTimer end
            if data.betaFlags then pm_npcBetaFlags = data.betaFlags end
        end,
    },
    eventHandlers = {
        BodyWeakpoints_DisarmedWeaponInfo = function(data)
            if data and data.weapon and data.weapon:isValid() then
                pm_droppedWeapon = data.weapon
                pm_disarmRecoverTimer = 0
            end
        end,
        PM_AllyShock = function(data) if not types.Actor.isDead(self) and (pm_npcBetaFlags.enableSmartAI ~= false) and math.random() <= 0.65 then pm_hesitateTimer = math.max(pm_hesitateTimer or 0, 1.05) end end,
        PM_SyncBetaFlags = function(f) if f then pm_npcBetaFlags = f; if f.enableSmartAI == false then pm_hesitateTimer = 0; desiredDirection = nil end end end,
        PM_ReceiveTraumaSpell = function(data) local fat = types.Actor.stats.dynamic.fatigue(self); if fat then fat.current = math.max(0, fat.current - 22) end end,
        PM_ReceiveGroupHeal = function(data)
            if types.Actor.isDead(self) then return end
            local hp = types.Actor.stats.dynamic.health(self)
            if hp then hp.current = math.min(hp.base, hp.current + ((data and data.amount) or 16)) end
            pcall(core.sound.playSound3d, 'restoration hit', self, { volume = 0.65, pitch = 1.12 })
        end,
        BodyWeakpoints_ApplyBurden = function(data)
            local fat = types.Actor.stats.dynamic.fatigue(self)
            if fat then fat.current = math.max(0, fat.current - 35) end
            pm_hesitateTimer = math.max(pm_hesitateTimer or 0, 1.4)
        end,
        BodyWeakpoints_ApplyHeadWeakness = function(data)
            if data and data.spellId then
                types.Actor.activeSpells(self):add({
                    id = data.spellId,
                    effects = { 0 },
                    caster = self.object,
                })
            end
        end,
    }
}


