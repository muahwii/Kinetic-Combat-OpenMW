local self = require('openmw.self')
local types = require('openmw.types')
local util = require('openmw.util')
local core = require('openmw.core')
local ui = require('openmw.ui')
local ambient = require('openmw.ambient')
local storage = require('openmw.storage')
local I = require('openmw.interfaces')

local secGeneral = storage.playerSection('SettingsBodyWeakpointsGeneral')
local secProcs   = storage.playerSection('SettingsBodyWeakpointsProcs')
local secDebuffs = storage.playerSection('SettingsBodyWeakpointsDebuffs')

local function getOpt(section, key, fallback)
    local v = section:get(key)
    if v == nil then return fallback end
    return v
end

-- Ranged Hitbox Thresholds (3D hitPos)
local HEAD_THRESHOLD = 0.84
local LEGS_THRESHOLD = 0.36
local ARM_MIN_RATIO = 0.38
local ARM_MAX_RATIO = 0.80
local ARM_LATERAL_MIN = 13.0

-- Roll 1: Contact Point Distribution by Swing Type
local SWING_WEIGHTS = {
    chop   = { torso = 60, head = 15, arm = 20, legs = 5 },
    slash  = { torso = 55, head = 5,  arm = 30, legs = 10 },
    thrust = { torso = 55, head = 5,  arm = 10, legs = 30 },
}

-- Fixed Secondary Constants
local SLOT_AR_BLOCK_MULT = 0.65
local HEAD_FATIGUE_BONUS = 18
local HEAD_BLIND_AGI_PENALTY = 15
local HEAD_BLIND_SOUND = 'Illusion Hit'
local ARM_FATIGUE_BONUS = 12
local LEGS_FATIGUE_BONUS = 15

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

-- State
local headDebuffTimer = 0
local appliedHeadIntDmg = 0
local appliedHeadAgiDmg = 0
local blindOverlay = nil
local debugMode = false
local headLockoutSwings = 0

local weakpointTimestamps = {}
local lastWeakpointRealTime = -999

local function announceLoaded()
    ui.showMessage('BodyWeakpoints loaded.')
    print('[BodyWeakpoints] Mod loaded successfully.')
end

local function setBlindOverlay(active)
    if active and not blindOverlay then
        local alpha = getOpt(secDebuffs, 'headBlindAlpha', 0.45)
        blindOverlay = ui.create({
            layer = 'HUD',
            type = ui.TYPE.Image,
            props = {
                relativeSize = util.vector2(1, 1),
                color = util.color.rgba(0, 0, 0, alpha),
                resource = ui.texture({ path = 'white' }),
            },
        })
    elseif not active and blindOverlay then
        blindOverlay:destroy()
        blindOverlay = nil
    end
end

local function getPlayerHeight()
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

local function rollSlotArmorBlock(zone, slotAR)
    if slotAR <= 0 then return false end
    local maxBlock = getOpt(secProcs, 'slotArBlockMax', 65)
    local blockChance = math.min(maxBlock, math.floor(slotAR * SLOT_AR_BLOCK_MULT))
    local roll = math.random(1, 100)
    if debugMode then
        print(string.format('[BodyWeakpoints] %s AR=%.1f | Armor Block Roll: %d vs %d%%',
            zone, slotAR, roll, blockChance))
    end
    return roll <= blockChance
end

local function canTriggerWeakpointProc()
    local now = core.getRealTime()
    local cd = getOpt(secGeneral, 'procCooldown', 4.0)
    local maxPerMin = getOpt(secGeneral, 'maxProcsPerMin', 4)

    if (now - lastWeakpointRealTime) < cd then
        return false
    end

    local valid = {}
    for _, t in ipairs(weakpointTimestamps) do
        if (now - t) <= 60.0 then
            table.insert(valid, t)
        end
    end
    weakpointTimestamps = valid

    return #weakpointTimestamps < maxPerMin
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

local function rollProcSuccess(zone)
    local chance = 0
    if zone == 'head' then
        chance = getOpt(secProcs, 'headProcChance', 15)
    elseif zone == 'arm' then
        chance = getOpt(secProcs, 'armProcChance', 20)
    elseif zone == 'legs' then
        chance = getOpt(secProcs, 'legProcChance', 25)
    end
    local roll = math.random(1, 100)
    if debugMode then
        print(string.format('[BodyWeakpoints] Proc roll for %s: rolled %d vs %d%%', zone, roll, chance))
    end
    return roll <= chance
end

local function applyHeadDebuff(duration, silent)
    local intStat = types.Actor.stats.attributes.intelligence(self)
    local agiStat = types.Actor.stats.attributes.agility(self)
    local intPenalty = getOpt(secDebuffs, 'headIntPenalty', 10)
    local dur = duration or getOpt(secDebuffs, 'headDuration', 2.0)

    if appliedHeadIntDmg < intPenalty then
        local addInt = math.min(intPenalty - appliedHeadIntDmg, math.max(0, intStat.base - intStat.damage))
        if addInt > 0 then
            intStat.damage = intStat.damage + addInt
            appliedHeadIntDmg = appliedHeadIntDmg + addInt
        end
    end

    if appliedHeadAgiDmg < HEAD_BLIND_AGI_PENALTY then
        local addAgi = math.min(HEAD_BLIND_AGI_PENALTY - appliedHeadAgiDmg, math.max(0, agiStat.base - agiStat.damage))
        if addAgi > 0 then
            agiStat.damage = agiStat.damage + addAgi
            appliedHeadAgiDmg = appliedHeadAgiDmg + addAgi
        end
    end

    headDebuffTimer = dur
    setBlindOverlay(true)
    if not silent then
        core.sendGlobalEvent('BodyWeakpoints_RequestHeadWeakness', { player = self.object })
        ambient.playSound(HEAD_BLIND_SOUND)
        ui.showMessage(string.format('Headshot — Concussed! (Blind, -%d Int & Weakness to Normal Weapons for %.1fs)',
            intPenalty, dur))
    end
end

local function clearHeadDebuff(notify)
    if appliedHeadIntDmg > 0 then
        local intStat = types.Actor.stats.attributes.intelligence(self)
        intStat.damage = math.max(0, intStat.damage - appliedHeadIntDmg)
        appliedHeadIntDmg = 0
    end
    if appliedHeadAgiDmg > 0 then
        local agiStat = types.Actor.stats.attributes.agility(self)
        agiStat.damage = math.max(0, agiStat.damage - appliedHeadAgiDmg)
        appliedHeadAgiDmg = 0
    end
    headDebuffTimer = 0
    setBlindOverlay(false)
    if notify then
        ui.showMessage('Your vision clears.')
    end
end

local function tryDisarm()
    local equip = types.Actor.getEquipment(self)
    local weapon = equip[types.Actor.EQUIPMENT_SLOT.CarriedRight]
    if not weapon or not types.Weapon.objectIsInstance(weapon) then
        return false
    end
    core.sendGlobalEvent('BodyWeakpoints_Disarm', {
        player = self.object,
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
        local height = getPlayerHeight()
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
    if not getOpt(secGeneral, 'enabled', true) then return end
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
        attack.damage.health = attack.damage.health * getOpt(secDebuffs, 'armDmgMult', 0.85)
        attack.damage.fatigue = (attack.damage.fatigue or 0) + ARM_FATIGUE_BONUS
    elseif zone == 'head' then
        headLockoutSwings = getOpt(secGeneral, 'headSwingLockout', 2)
        attack.damage.health = attack.damage.health * getOpt(secDebuffs, 'headDmgMult', 1.75)
        attack.damage.fatigue = (attack.damage.fatigue or 0) + HEAD_FATIGUE_BONUS
    elseif zone == 'legs' then
        attack.damage.health = attack.damage.health * getOpt(secDebuffs, 'legDmgMult', 1.0)
        attack.damage.fatigue = (attack.damage.fatigue or 0) + LEGS_FATIGUE_BONUS
    end

    local arPct = getOpt(secProcs, 'slotArReduction', 15) / 100.0
    local arMitigation = slotAR * arPct
    if arMitigation > 0 then
        attack.damage.health = math.max(1.0, attack.damage.health - arMitigation)
    end

    if debugMode then
        ui.showMessage(string.format('[DEBUG] Spot: %s | SlotAR: %.1f (-%.1f dmg) | HeadLock: %d',
            zone, slotAR, arMitigation, headLockoutSwings))
    end

    if zone == 'torso' then
        return
    end

    if not canTriggerWeakpointProc() or not rollProcSuccess(zone) then
        if zone == 'head' then
            ui.showMessage('Head Hit! (Glanced)')
        elseif zone == 'arm' then
            ui.showMessage('Arm Hit!')
        elseif zone == 'legs' then
            ui.showMessage('Leg Hit!')
        end
        return
    end

    if rollSlotArmorBlock(zone, slotAR) then
        if zone == 'head' then
            ui.showMessage('Head Hit — Your helmet deflected the concussion!')
        elseif zone == 'arm' then
            ui.showMessage('Arm Hit — Your arm armor prevented a disarm!')
        elseif zone == 'legs' then
            ui.showMessage('Leg Hit — Your leg armor absorbed the blow!')
        end
        return
    end

    recordWeakpointProc()

    if zone == 'arm' then
        if tryDisarm() then
            ui.showMessage('Arm Hit — Your weapon was knocked from your hand!')
        else
            ui.showMessage('Arm Hit!')
        end
    elseif zone == 'head' then
        applyHeadDebuff(nil, false)
    elseif zone == 'legs' then
        core.sendGlobalEvent('BodyWeakpoints_RequestBurden', { player = self.object })
    end
end

I.Combat.addOnHitHandler(onHit)

local debugInterface = {
    toggle = function()
        debugMode = not debugMode
        ui.showMessage('BodyWeakpoints Debug: ' .. (debugMode and 'ON' or 'OFF'))
    end,
    ar = function()
        ui.showMessage(string.format('Slot AR — Head: %.1f | Torso: %.1f | Arms: %.1f | Legs: %.1f',
            getZoneEffectiveAR('head'),
            getZoneEffectiveAR('torso'),
            getZoneEffectiveAR('arm'),
            getZoneEffectiveAR('legs')))
    end,
    head = function()
        applyHeadDebuff(nil, false)
    end,
    arm = function()
        if tryDisarm() then
            ui.showMessage('[DEBUG] Arm Hit — Disarmed!')
        else
            ui.showMessage('[DEBUG] Arm Hit — No weapon equipped to drop.')
        end
    end,
    legs = function()
        core.sendGlobalEvent('BodyWeakpoints_RequestBurden', { player = self.object })
    end,
    clear = function()
        clearHeadDebuff(true)
    end,
}

return {
    interfaceName = 'BodyWeakpointsDebug',
    interface = debugInterface,
    engineHandlers = {
        onInit = function()
            announceLoaded()
        end,

        onUpdate = function(dt)
            if headDebuffTimer > 0 then
                headDebuffTimer = headDebuffTimer - dt
                if headDebuffTimer <= 0 then
                    clearHeadDebuff(true)
                end
            end
        end,

        onInactive = function()
            setBlindOverlay(false)
        end,

        onSave = function()
            local remaining = headDebuffTimer
            clearHeadDebuff(false)
            return { headDebuffTimer = remaining }
        end,

        onLoad = function(data)
            if data and data.headDebuffTimer and data.headDebuffTimer > 0 then
                applyHeadDebuff(data.headDebuffTimer, true)
            end
            announceLoaded()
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
                ui.showMessage('Leg Hit — Rooted by 1000 Burden for 5 seconds!')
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
        BodyWeakpoints_Notify = function(data)
            if data and data.msg then
                ui.showMessage(data.msg)
            end
        end,
    }
}
