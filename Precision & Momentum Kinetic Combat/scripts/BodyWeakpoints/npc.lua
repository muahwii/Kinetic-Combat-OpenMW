local self = require('openmw.self')
local types = require('openmw.types')
local util = require('openmw.util')
local core = require('openmw.core')
local nearby = require('openmw.nearby')
local I = require('openmw.interfaces')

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

-- Roll 1: Contact Point Distribution by Player Swing Type (Lowered head weight)
local SWING_WEIGHTS = {
    chop   = { torso = 60, head = 15, arm = 20, legs = 5 },
    slash  = { torso = 55, head = 5,  arm = 30, legs = 10 },
    thrust = { torso = 55, head = 5,  arm = 10, legs = 30 },
}

-- Roll 2: Proc Chance (%) when NPC weakpoint is hit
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
local HEAD_DMG_MULT = 1.75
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

local function getActorHeight()
    local bbox = self:getBoundingBox()
    if bbox and bbox.halfSize and bbox.halfSize.z > 0 then
        return bbox.halfSize.z * 2
    end
    return 124 * self.scale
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
        return getSkillValue(types.NPC.stats.skills.unarmored(self))
    elseif record.weight <= lightMax then
        return getSkillValue(types.NPC.stats.skills.lightarmor(self))
    elseif record.weight <= medMax then
        return getSkillValue(types.NPC.stats.skills.mediumarmor(self))
    else
        return getSkillValue(types.NPC.stats.skills.heavyarmor(self))
    end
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

    if totalWeight == 0 then return 0 end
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

local function rollWeightedZone(weights)
    local roll = math.random(1, 100)
    local acc = weights.torso
    if roll <= acc then return 'torso' end
    acc = acc + weights.head
    if roll <= acc then return 'head' end
    acc = acc + weights.arm
    if roll <= acc then return 'arm' end
    return 'legs'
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

local function resolveBodyZone(attack)
    local isMelee = (attack.sourceType == 'melee')
    local swingType = attack.type and string.lower(tostring(attack.type)) or nil

    if isMelee and swingType and SWING_WEIGHTS[swingType] then
        return rollWeightedZone(SWING_WEIGHTS[swingType])
    end

    if attack.hitPos then
        local height = getActorHeight()
        local offset = attack.hitPos - self.position
        local ratio = math.max(0, math.min(1, offset.z / height))

        local yaw = self.rotation:getYaw()
        local rightVec = util.vector3(math.cos(yaw), -math.sin(yaw), 0)
        local lateralDist = math.abs(rightVec:dot(offset)) / self.scale

        if ratio >= HEAD_THRESHOLD then
            return 'head'
        elseif ratio >= ARM_MIN_RATIO and ratio <= ARM_MAX_RATIO and lateralDist >= ARM_LATERAL_MIN then
            return 'arm'
        elseif ratio < LEGS_THRESHOLD then
            return 'legs'
        end
    end

    return 'torso'
end

local function onHit(attack)
    if not attack.attacker or not types.Player.objectIsInstance(attack.attacker) then
        return
    end
    if not attack.damage or not attack.damage.health or attack.damage.health <= 0 then
        return
    end

    local zone = resolveBodyZone(attack)

    if headLockoutSwings > 0 then
        headLockoutSwings = headLockoutSwings - 1
        if zone == 'head' then
            zone = 'torso'
        end
    end

    local slotAR = getZoneEffectiveAR(zone)

    if zone == 'arm' then
        attack.damage.health = attack.damage.health * ARM_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + ARM_FATIGUE_BONUS
    elseif zone == 'head' then
        headLockoutSwings = HEAD_SWING_LOCKOUT
        attack.damage.health = attack.damage.health * HEAD_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + HEAD_FATIGUE_BONUS
    elseif zone == 'legs' then
        attack.damage.health = attack.damage.health * LEGS_DMG_MULT
        attack.damage.fatigue = (attack.damage.fatigue or 0) + LEGS_FATIGUE_BONUS
    end

    local arMitigation = slotAR * SLOT_AR_DMG_REDUCTION
    if arMitigation > 0 then
        attack.damage.health = math.max(1.0, attack.damage.health - arMitigation)
    end

    if zone == 'torso' then
        return
    end

    local chance = PROC_CHANCE[zone] or 0
    if not canTriggerWeakpointProc() or math.random(1, 100) > chance then
        if zone == 'head' then
            notifyPlayer(attack, 'Enemy Head Hit!')
        elseif zone == 'arm' then
            notifyPlayer(attack, 'Enemy Arm Hit!')
        elseif zone == 'legs' then
            notifyPlayer(attack, 'Enemy Leg Hit!')
        end
        return
    end

    if rollSlotArmorBlock(slotAR) then
        if zone == 'head' then
            notifyPlayer(attack, 'Enemy Helmet deflected your concussion!')
        elseif zone == 'arm' then
            notifyPlayer(attack, 'Enemy Arm Armor prevented a disarm!')
        elseif zone == 'legs' then
            notifyPlayer(attack, 'Enemy Leg Armor absorbed the blow!')
        end
        return
    end

    recordWeakpointProc()

    if zone == 'arm' then
        if tryDisarm() then
            notifyPlayer(attack, 'Disarmed enemy weapon!')
        else
            notifyPlayer(attack, 'Enemy Arm Hit!')
        end
    elseif zone == 'head' then
        applyHeadDebuff(HEAD_DEBUFF_DURATION)
        notifyPlayer(attack, 'Headshot — Enemy Dazed (2s)!')
    elseif zone == 'legs' then
        core.sendGlobalEvent('BodyWeakpoints_RequestBurden', { target = self.object })
        notifyPlayer(attack, 'Leg Hit — Enemy Rooted (5s)!')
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
    for _, actor in ipairs(nearby.actors) do
        if types.Player.objectIsInstance(actor) and (actor.position - self.position):length() <= 260 then
            return true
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

return {
    engineHandlers = {
        onUpdate = function(dt)
            if dt <= 0 then return end

            if headDebuffTimer > 0 then
                headDebuffTimer = headDebuffTimer - dt
                self.controls.use = 0
                if headDebuffTimer <= 0 then
                    clearHeadDebuff()
                end
                return
            end

            if types.Actor.isDead(self) then return end

            if not isUsingMelee() then
                desiredDirection = nil
                return
            end

            timer = timer + dt
            if timer >= TARGET_INTERVAL then
                timer = 0
                if hasNearbyPlayer() then
                    desiredDirection = rollAimTarget()
                else
                    desiredDirection = nil
                end
            end

            if desiredDirection and self.controls.use > 0 then
                if desiredDirection == 'chop' then
                    self.controls.movement = 0
                    self.controls.sideMovement = 0
                elseif desiredDirection == 'slash' then
                    self.controls.sideMovement = 1
                elseif desiredDirection == 'thrust' then
                    self.controls.movement = 1
                    self.controls.sideMovement = 0
                end
            end
        end,

        onInactive = clearHeadDebuff,
        onSave = function()
            clearHeadDebuff()
            return {}
        end,
    },
    eventHandlers = {
        BodyWeakpoints_ApplyBurden = function(data)
            if data and data.spellId then
                types.Actor.activeSpells(self):add({
                    id = data.spellId,
                    effects = { 0 },
                    caster = self.object,
                })
            end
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
