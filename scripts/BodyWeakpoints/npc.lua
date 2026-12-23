local animation = require('openmw.animation')
local pm_npcBetaFlags = { masterModEnabled = true, enableLimbTrauma = true }
local pm_traumaTimers = { weapon_arm = 0, shield_arm = 0, leg = 0, head = 0 }
local pm_zoneDents = { head = 0, torso = 0, leftarm = 0, rightarm = 0, legs = 0 }
local pm_hesitateTimer = 0
local pm_playerCameraPitch = nil
local self = require('openmw.self')
local types = require('openmw.types')
local util = require('openmw.util')
local core = require('openmw.core')
local nearby = require('openmw.nearby')
local I = require('openmw.interfaces')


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

local pm_npcShieldBoxCache = {}
local function pm_getNpcShieldMeshBox(nShield, shRec)
    local recId = string.lower(tostring(nShield.recordId or ''))
    if recId ~= '' and pm_npcShieldBoxCache[recId] then
        return pm_npcShieldBoxCache[recId]
    end
    local wMesh, hMesh = 22.0, 28.0
    if nShield.getBoundingBox then
        local okB, box = pcall(function() return nShield:getBoundingBox() end)
        if okB and box and box.halfSize then
            local horiz = math.max(box.halfSize.x or 0, box.halfSize.y or 0)
            local hz = box.halfSize.z or 0
            if horiz > 2.0 then wMesh = math.max(12.0, math.min(44.0, horiz)) end
            if hz > 2.0 then hMesh = math.max(14.0, math.min(56.0, hz)) end
        end
    end
    local wt = (shRec and shRec.weight) or 10.0
    local isTower = (string.find(recId, 'tower', 1, true) ~= nil) or (hMesh >= 36.0) or (wt >= 16.0)
    local isBuckler = (not isTower) and ((string.find(recId, 'buckler', 1, true) ~= nil) or (wMesh <= 16.0 and hMesh <= 20.0) or (wt <= 6.0))
    local widthNorm = math.max(0.0, math.min(1.0, (wMesh - 12.0) / 28.0))
    local out = {
        minDot = isTower and 0.36 or (isBuckler and 0.62 or (0.60 - widthNorm * 0.22)),
        plateRadius = math.max(16.0, wMesh),
        isTower = isTower,
    }
    if recId ~= '' then pm_npcShieldBoxCache[recId] = out end
    return out
end

local function pm_tryNpcDirectionalShieldBlock(attack, zone)
    if not attack or not attack.attacker or not attack.attacker:isValid() then return false end
    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Magic then return false end
    if types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then return false end

    local nShield = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
    if not nShield or not nShield:isValid() or not types.Armor.objectIsInstance(nShield) then return false end
    local shRec = types.Armor.record(nShield)
    if not shRec or shRec.type ~= types.Armor.TYPE.Shield then return false end

    local shBox = pm_getNpcShieldMeshBox(nShield, shRec)
    local dx = attack.attacker.position.x - self.position.x
    local dy = attack.attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= 0.001 then return false end
    local yaw = self.rotation:getYaw()
    local fwdDot = (dx * math.sin(yaw) + dy * math.cos(yaw)) / dist
    local isInnerClose = (dist <= (shBox.plateRadius + 22.0) and fwdDot >= 0.38)
    local effMinDot = isInnerClose and 0.38 or shBox.minDot
    if fwdDot < effMinDot then return false end

    local blkSkill = (types.NPC and types.NPC.stats and types.NPC.stats.skills and types.NPC.stats.skills.block(self).modified) or 25
    local isTopRimSkim = (zone == 'head') and (not shBox.isTower)
    local isSideRimSkim = (not isInnerClose) and (fwdDot < (effMinDot + 0.08))

    if isTopRimSkim or isSideRimSkim then
        local rawDmg = (attack.damage and attack.damage.health) or 10
        local slipFrac = isTopRimSkim and math.max(0.22, 0.48 - (blkSkill * 0.0025)) or 0.25
        if attack.damage then
            attack.damage.health = math.max(2, math.floor(rawDmg * slipFrac + 0.5))
            attack.damage.fatigue = math.max(2, math.floor((attack.damage.fatigue or 6) * 0.5))
        end
        local fxPos = self.position + util.vector3(math.sin(yaw) * (shBox.plateRadius + 10.0), math.cos(yaw) * (shBox.plateRadius + 10.0), isTopRimSkim and 116 or 88)
        core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'shield_skim', sparks = true, hitstop = false })
        return true
    end

    local fat = types.Actor.stats.dynamic.fatigue(self)
    local fatRatio = (fat and fat.base and fat.base > 0) and math.max(0.25, math.min(1.0, fat.current / fat.base)) or 1.0
    local shAR = shRec.baseArmor or 15
    local blockChance = math.max(15.0, math.min(68.0, (12.0 + (blkSkill * 0.55) + (shAR * 0.08)) * (0.60 + 0.40 * fatRatio)))
    if (math.random() * 100.0) > blockChance then
        return false
    end

    local rawDmg = (attack.damage and attack.damage.health) or 10
    local stamCost = math.max(3, math.floor(rawDmg * math.max(0.30, 0.85 - (blkSkill * 0.005)) + 0.5))
    if fat then fat.current = math.max(0, fat.current - stamCost) end
    attack.successful = false
    if attack.damage then
        attack.damage.health = 0
        attack.damage.fatigue = 0
    end
    local fxPos = self.position + util.vector3(math.sin(yaw) * (shBox.plateRadius + 10.0), math.cos(yaw) * (shBox.plateRadius + 10.0), 88)
    core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'shield_skim', sparks = true, hitstop = false })
    return true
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
local pm_wasDisarmed = false
local pm_disarmRecoverTimer = 0
local pm_redrawWeaponTimer = 0
local pm_lastBackupCheck = -10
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

local okGenNpc, PM_GEN_NPC_BOXES = pcall(require, 'scripts.weaponcleave.creature_hitboxes_generated')
local pm_npcGenCreatures = (okGenNpc and type(PM_GEN_NPC_BOXES) == 'table' and PM_GEN_NPC_BOXES.creatures) or {}
local pm_npcGenRaces     = (okGenNpc and type(PM_GEN_NPC_BOXES) == 'table' and PM_GEN_NPC_BOXES.races) or {}
local pm_npcGenNpcs      = (okGenNpc and type(PM_GEN_NPC_BOXES) == 'table' and PM_GEN_NPC_BOXES.npcs) or {}
local function pm_getNpcCompactBounds(actor)
    local s = math.max(0.1, actor.scale or 1)
    local recId = string.lower(tostring(actor.recordId or ''))
    if types.NPC.objectIsInstance(actor) then
        local nProf = pm_npcGenNpcs[recId]
        if nProf and nProf.hx and nProf.hy and nProf.hz then
            return math.max(4.0, nProf.hx * s), math.max(4.0, nProf.hy * s), math.max(8.0, nProf.hz * 2.0 * s)
        end
        local nRec = types.NPC.record(actor)
        local rId = nRec and string.lower(tostring(nRec.race or '')) or ''
        local rProf = pm_npcGenRaces[rId]
        if rProf then
            local isFem = (nRec and nRec.isMale == false)
            local rhx = isFem and rProf.fHx or rProf.mHx
            local rhy = isFem and rProf.fHy or rProf.mHy
            local rhz = isFem and rProf.fHz or rProf.mHz
            if rhx and rhy and rhz then return rhx * s, rhy * s, rhz * 2.0 * s end
        end
    elseif types.Creature.objectIsInstance(actor) then
        local cProf = pm_npcGenCreatures[recId]
        if cProf and cProf.hx and cProf.hy and cProf.hz then
            return math.max(4.0, cProf.hx * s), math.max(4.0, cProf.hy * s), math.max(8.0, cProf.hz * 2.0 * s)
        end
    end
    local bbox = actor:getBoundingBox()
    if bbox and bbox.halfSize and bbox.halfSize.z > 0 then
        return math.max(4.0, bbox.halfSize.x * 0.80), math.max(4.0, bbox.halfSize.y * 0.80), math.max(6.0, bbox.halfSize.z) * 2.0
    end
    return 14.4 * s, 14.4 * s, 124.0 * s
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
            local eyeZ = types.Player.objectIsInstance(atk) and 114.0 or (select(3, pm_getNpcCompactBounds(atk)) * 0.88)
            local eyePos = atk.position + util.vector3(0, 0, eyeZ)
            local atkYaw = atk.rotation:getYaw()
            local pitch = (types.Player.objectIsInstance(atk) and pm_playerCameraPitch) or atk.rotation:getPitch()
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

        local eqRight = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
        local hasWeaponEquipped = (eqRight ~= nil and eqRight:isValid() and types.Weapon.objectIsInstance(eqRight))

        local isFlyer = (hx > hy * 1.45)
        if isFlyer then
            if zRatio >= 0.55 and forwardDist >= (hy * 0.30) then
                return 'head', 'head'
            elseif zRatio < 0.45 then
                return 'legs', 'legs'
            end
            return 'torso', 'torso'
        elseif isQuadruped then
            if zRatio <= 0.34 then
                return 'legs', 'legs'
            elseif forwardDist >= (halfWidth * 0.48) and zRatio >= 0.45 then
                return 'head', 'head'
            end
            return 'torso', 'torso'
        else
            if zRatio >= 0.68 then
                return 'head', 'head'
            elseif zRatio <= 0.45 then
                return 'legs', 'legs'
            elseif hasWeaponEquipped and zRatio > 0.45 and zRatio <= 0.56 and (lateralDist >= (10.5 * math.max(0.5, self.scale or 1.0)) or forwardDist >= (8.5 * math.max(0.5, self.scale or 1.0))) then
                local handSide = (forwardDist >= (8.5 * math.max(0.5, self.scale or 1.0)) and lateralDist < (8.0 * math.max(0.5, self.scale or 1.0))) and 'rightarm' or armSide
                return 'arm', handSide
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

    if self.controls and (self.controls.use or 0) > 0 and (attack.damage.health or 0) > 0 then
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
        if pm_tryNpcDirectionalShieldBlock(attack, zone) then return end
    if headLockoutSwings > 0 then
            headLockoutSwings = headLockoutSwings - 1
            if mZone == 'head' then mZone = 'torso' end
        end
        if mZone == 'head' and (pm_npcBetaFlags.enableLimbTrauma ~= false) then
            headLockoutSwings = HEAD_SWING_LOCKOUT
            attack.damage.health = attack.damage.health * HEAD_DMG_MULT
            if canTriggerWeakpointProc() and math.random(1, 100) <= (PROC_CHANCE.head or 35) then
                recordWeakpointProc()
    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Ranged and attack.attacker and types.Player.objectIsInstance(attack.attacker) then
        local pHp = attack.hitPos or (self.position + util.vector3(0, 0, 80))
        local pDist = (self.position - attack.attacker.position):length()
        local pDmg = (attack.damage and attack.damage.health) or 0
        attack.attacker:sendEvent('PM_DevProjectileHit', { target = self.object, hitPos = pHp, zone = string.upper(tostring(subZone or zone or 'TORSO')), dist = pDist, dmg = pDmg })
    end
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
            local hitExposedLegs = (zone == 'legs')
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

    if pm_tryNpcDirectionalShieldBlock(attack, zone) then return end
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
    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Ranged and attack.attacker and types.Player.objectIsInstance(attack.attacker) then
        local pHp = attack.hitPos or (self.position + util.vector3(0, 0, 80))
        local pDist = (self.position - attack.attacker.position):length()
        local pDmg = (attack.damage and attack.damage.health) or 0
        attack.attacker:sendEvent('PM_DevProjectileHit', { target = self.object, hitPos = pHp, zone = string.upper(tostring(subZone or zone or 'TORSO')), dist = pDist, dmg = pDmg })
    end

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

            if pm_redrawWeaponTimer > 0 then
                pm_redrawWeaponTimer = math.max(0, pm_redrawWeaponTimer - dt)
                if pm_redrawWeaponTimer <= 0 and types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then
                    pcall(types.Actor.setStance, self, types.Actor.STANCE.Weapon)
                end
            end
            if pm_disarmRecoverTimer > 0 then pm_disarmRecoverTimer = math.max(0, pm_disarmRecoverTimer - dt) end
            local curRight = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
            if curRight then pm_wasDisarmed = false end
            if pm_wasDisarmed and not curRight then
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
                        local maxStep = 7.5 * dt
                        self.controls.yawChange = math.max(-maxStep, math.min(maxStep, diffY * math.min(1, 10.0 * dt)))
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
        end,

        onInactive = clearHeadDebuff,
        onSave = function()
            clearHeadDebuff()
            return {
                zoneDents = pm_zoneDents,
                traumaTimers = pm_traumaTimers,
                hesitateTimer = pm_hesitateTimer,
                betaFlags = pm_npcBetaFlags,
            }
        end,
        onLoad = function(data)
            pm_droppedWeapon = nil; pm_disarmRecoverTimer = 0; pm_wasDisarmed = false
            if not data then return end
            if data.zoneDents then pm_zoneDents = data.zoneDents end
            if data.traumaTimers then pm_traumaTimers = data.traumaTimers end
            if data.hesitateTimer then pm_hesitateTimer = data.hesitateTimer end
            if data.betaFlags then pm_npcBetaFlags = data.betaFlags end
        end,
    },
    eventHandlers = {
        BodyWeakpoints_DisarmedWeaponInfo = function(data)
            if data and data.weapon and data.weapon:isValid() then
                pm_droppedWeapon = data.weapon
                pm_disarmRecoverTimer = 1.2
                pm_wasDisarmed = true
            end
        end,
        PM_AllyShock = function(data) if not types.Actor.isDead(self) and math.random() <= 0.65 then pm_hesitateTimer = math.max(pm_hesitateTimer or 0, 1.05) end end,
        PM_HandleShove = function(data)
            if types.Actor.isDead(self) or not data then return end
            pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
            pm_hesitateTimer = math.max(pm_hesitateTimer or 0, 0.55)
            local fat = types.Actor.stats.dynamic.fatigue(self)
            if fat then fat.current = math.max(0, fat.current - (data.poiseDamage or 26)) end
            if data.attacker and data.attacker:isValid() then
                local dir = self.position - data.attacker.position
                dir = util.vector3(dir.x, dir.y, 0)
                if dir:length() > 0.01 then
                    dir = dir:normalize()
                    local step = data.pushDist or 40
                    local startPos = self.position + util.vector3(0, 0, 48)
                    local okRay, ray = pcall(nearby.castRay, startPos, startPos + dir * (step + 24), { ignore = { self.object } })
                    local safeDist = (okRay and ray and ray.hit) and math.max(0, ((ray.hitPos - startPos):length() - 24)) or step
                    if safeDist >= 4 then
                        core.sendGlobalEvent('PM_PushActor', { actor = self.object, pos = self.position + dir * safeDist })
                    end
                end
            end
        end,
        PM_BladeClashResult = function(data)
            if types.Actor.isDead(self) or not data then return end
            pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
            pm_hesitateTimer = math.max(pm_hesitateTimer or 0, data.wonByPlayer and 0.60 or 0.25)
            local fat = types.Actor.stats.dynamic.fatigue(self)
            local drain = data.fatigueDrain or (data.wonByPlayer and 24 or 12)
            if fat then fat.current = math.max(0, fat.current - drain) end
            if (data.chipDmg or 0) > 0 then
                local hp = types.Actor.stats.dynamic.health(self)
                if hp then hp.current = math.max(1, hp.current - data.chipDmg) end
            end
            if data.attacker and data.attacker:isValid() then
                local dir = self.position - data.attacker.position
                dir = util.vector3(dir.x, dir.y, 0)
                if dir:length() > 0.01 then
                    dir = dir:normalize()
                    local step = data.pushDist or 36
                    local startPos = self.position + util.vector3(0, 0, 48)
                    local okRay, ray = pcall(nearby.castRay, startPos, startPos + dir * (step + 24), { ignore = { self.object } })
                    local safeDist = (okRay and ray and ray.hit) and math.max(0, ((ray.hitPos - startPos):length() - 24)) or step
                    if safeDist >= 4 then
                        core.sendGlobalEvent('PM_PushActor', { actor = self.object, pos = self.position + dir * safeDist })
                    end
                end
            end
        end,
        PM_SyncPlayerPitch = function(data) if data and type(data.pitch) == 'number' then pm_playerCameraPitch = data.pitch end end,
        PM_SyncBetaFlags = function(f) if f then pm_npcBetaFlags = f end end,
        PM_ReceiveTraumaSpell = function(data) local fat = types.Actor.stats.dynamic.fatigue(self); if fat then fat.current = math.max(0, fat.current - 22) end end,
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


