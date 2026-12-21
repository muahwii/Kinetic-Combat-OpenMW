local pm_arrowDeflect = require('scripts.BodyWeakpoints.arrow_deflect')
local pm_playerZoneDents = { head = 0, torso = 0, leftarm = 0, rightarm = 0, legs = 0 }
local input = require('openmw.input')
local self = require('openmw.self')
local types = require('openmw.types')
local util = require('openmw.util')
local core = require('openmw.core')
local L = core.l10n('PrecisionAndMomentum')
local ui = require('openmw.ui')
local ambient = require('openmw.ambient')
local animation = require('openmw.animation')
local camera = require('openmw.camera')
local storage = require('openmw.storage')
local I = require('openmw.interfaces')
local function bw_nativeRumble(l, r, ms) if I.OpenMWNative and I.OpenMWNative.rumble then I.OpenMWNative.rumble(l, r, ms) end end
local bw_glancePitch, bw_glanceRoll = 0, 0
local function bw_playGlanceFeedback(zone, isArmorBlock)
    local snd = isArmorBlock and 'Armor Hit Heavy' or 'Armor Hit Medium'
    local pitch = (zone == 'head') and 1.30 or ((zone == 'arm') and 1.12 or 0.94)
    local vol = isArmorBlock and 0.85 or 0.55
    pcall(function() ambient.playSound(snd, { volume = vol, pitch = pitch }) end)
    if isArmorBlock then
        bw_nativeRumble(0.35, 0.35, 70)
        local dir = (math.random(0, 1) == 0) and -1 or 1
        bw_glancePitch = (zone == 'head') and -0.018 or -0.010
        bw_glanceRoll = ((zone == 'head') and 0.024 or 0.014) * dir
        if camera and camera.setExtraPitch and camera.setExtraRoll then
            camera.setExtraPitch(bw_glancePitch)
            camera.setExtraRoll(bw_glanceRoll)
        end
    end
end

local secGeneral = storage.playerSection('SettingsBodyWeakpointsGeneral')
local secProcs   = storage.playerSection('SettingsBodyWeakpointsProcs')
local secDebuffs = storage.playerSection('SettingsBodyWeakpointsDebuffs')

local function getOpt(section, key, fallback)
    local v = section:get(key)
    if v == nil then return fallback end
    return v
end

local function bw_showMessage(msg)
    if getOpt(secGeneral, 'showMessages', false) then
        ui.showMessage(msg)
    end
end


-- Fixed Secondary Constants
local SLOT_AR_BLOCK_MULT = 0.65
local HEAD_FATIGUE_BONUS = 18
local HEAD_BLIND_AGI_PENALTY = 15
local HEAD_BLIND_SOUND = 'Illusion Hit'
local ARM_FATIGUE_BONUS = 12
local LEGS_FATIGUE_BONUS = 15

local ZONE_SLOTS = {
    head     = { types.Actor.EQUIPMENT_SLOT.Helmet },
    torso    = { types.Actor.EQUIPMENT_SLOT.Cuirass },
    leftarm  = { types.Actor.EQUIPMENT_SLOT.LeftPauldron, types.Actor.EQUIPMENT_SLOT.LeftGauntlet },
    rightarm = { types.Actor.EQUIPMENT_SLOT.RightPauldron, types.Actor.EQUIPMENT_SLOT.RightGauntlet },
    arm      = {
        types.Actor.EQUIPMENT_SLOT.LeftPauldron,
        types.Actor.EQUIPMENT_SLOT.RightPauldron,
        types.Actor.EQUIPMENT_SLOT.LeftGauntlet,
        types.Actor.EQUIPMENT_SLOT.RightGauntlet,
    },
    legs     = {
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
local legRootTimer = 0
local appliedLegSpeedPenalty = 0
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

local blindTex = nil
local pm_partialBlindActive = false
local pm_partialBlindFloorHp = nil
local pm_lastGameTimeHours = nil
local pm_headTraumaAccum = 0
local pm_headTraumaDecayTime = 0
local pm_concussionImmuneUntil = 0

local function pm_getEffectiveBlindAlpha(isAcute)
    if isAcute then
        return math.max(0.0, math.min(0.85, getOpt(secDebuffs, 'headBlindAlpha', 0.55)))
    end
    return 0
end

local pm_lastBlindAlpha = -1

local function setBlindOverlay(active, forceHide)
    local alpha = 0
    if not forceHide then
        if active then
            alpha = pm_getEffectiveBlindAlpha(true)
        elseif pm_partialBlindActive then
            active = true
            alpha = 0.40
        end
    else
        active = false
    end

    if active and alpha and alpha > 0 then
        if blindOverlay and math.abs((pm_lastBlindAlpha or -1) - alpha) < 0.001 then
            return
        end
        pm_lastBlindAlpha = alpha
        pcall(function()
            if not blindTex then
                blindTex = ui.texture({ path = 'white' })
            end
            if not blindOverlay then
                local blindLayer = (ui.layers and ui.layers.indexOf and ui.layers.indexOf('FadeToBlack')) and 'FadeToBlack' or ((ui.layers and ui.layers.indexOf and ui.layers.indexOf('Windows')) and 'Windows' or 'HUD')
                blindOverlay = ui.create({
                    layer = blindLayer,
                    type = ui.TYPE.Image,
                    props = {
                        relativeSize = util.vector2(1, 1),
                        color = util.color.rgba(0, 0, 0, alpha),
                        resource = blindTex,
                        visible = true,
                    },
                })
            else
                blindOverlay.layout.props.color = util.color.rgba(0, 0, 0, alpha)
                blindOverlay.layout.props.visible = true
                blindOverlay:update()
            end
        end)
    elseif blindOverlay and pm_lastBlindAlpha ~= 0 then
        pm_lastBlindAlpha = 0
        pcall(function()
            blindOverlay.layout.props.visible = false
            blindOverlay:update()
        end)
    end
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
    local cd = getOpt(secProcs, 'procCooldown', 4.0)
    local maxPerMin = getOpt(secProcs, 'maxProcsPerMin', 12)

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

local function pm_rollHeadConcussion(rawDamage)
    local now = core.getSimulationTime()
    if now < (pm_concussionImmuneUntil or 0) then
        return false
    end
    if now > pm_headTraumaDecayTime then
        pm_headTraumaAccum = 0
    end
    local baseChance = getOpt(secProcs, 'headProcChance', 10)
    local maxHp = 100
    local hpStat = types.Actor.stats and types.Actor.stats.dynamic and types.Actor.stats.dynamic.health(self)
    if hpStat and hpStat.base and hpStat.base > 0 then maxHp = hpStat.base end

    local dmg = math.max(0, rawDamage or 0)
    pm_headTraumaAccum = pm_headTraumaAccum + dmg
    pm_headTraumaDecayTime = now + 5.0

    local headAR = (getZoneEffectiveAR and getZoneEffectiveAR('head')) or 0
    local helmDmgBonus = headAR * 0.25
    local helmTraumaBonus = headAR * 0.40
    local heavyThreshold = math.max(22, maxHp * 0.16) + helmDmgBonus
    local isHeavyHeadshot = (dmg >= heavyThreshold) or ((dmg / maxHp) >= 0.22) or (pm_headTraumaAccum >= (math.max(26, maxHp * 0.28) + helmTraumaBonus))
    local rawChance = isHeavyHeadshot and 100 or baseChance

    local blockStat = types.NPC and types.NPC.stats and types.NPC.stats.skills and types.NPC.stats.skills.block(self)
    local blockSkill = getSkillValue(blockStat)
    local equip = types.Actor.getEquipment(self)
    local leftItem = equip and equip[types.Actor.EQUIPMENT_SLOT.CarriedLeft]
    local hasShield = leftItem and leftItem:isValid() and types.Armor.objectIsInstance(leftItem)
    local blockFactor = hasShield and 0.0095 or 0.0055
    local helmMitigation = math.min(0.25, headAR * 0.003)
    local mitigation = math.min(0.95, math.max(0, (blockSkill * blockFactor) + helmMitigation))
    local finalChance = math.max(5, math.floor(rawChance * (1.0 - mitigation) + 0.5))

    local roll = math.random(1, 100)
    if debugMode then
        print(string.format('[BodyWeakpoints] Head concussion: dmg=%.1f heavy=%s block=%d mit=%.0f%% final=%d%% roll=%d',
            dmg, tostring(isHeavyHeadshot), blockSkill, mitigation * 100, finalChance, roll))
    end
    if roll <= finalChance then
        pm_headTraumaAccum = 0
        return true
    end
    return false
end

local function rollProcSuccess(zone)
    local chance = 0
    if zone == 'head' then
        chance = getOpt(secProcs, 'headProcChance', 10)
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
    pm_partialBlindActive = false
    local hpStat = types.Actor.stats and types.Actor.stats.dynamic and types.Actor.stats.dynamic.health(self)
    pm_partialBlindFloorHp = hpStat and hpStat.current or nil
    pm_lastGameTimeHours = core.getGameTime and (core.getGameTime() / 3600.0) or nil
    setBlindOverlay(true)
    if not silent then
        bw_nativeRumble(0.95, 1.0, 260)
        ambient.playSound(HEAD_BLIND_SOUND)
        bw_showMessage(string.format('Headshot - Concussed! (Blind & -%d Int for %.1fs)',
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
    pm_partialBlindActive = false
    pm_partialBlindFloorHp = nil
    setBlindOverlay(false)
    if notify then
        pm_concussionImmuneUntil = core.getSimulationTime() + 6.0
        bw_showMessage(L('vision_clears'))
    end
end

local function tryDisarm()
    local equip = types.Actor.getEquipment(self)
    local weapon = equip[types.Actor.EQUIPMENT_SLOT.CarriedRight]
    if not weapon or not types.Weapon.objectIsInstance(weapon) or types.Armor.objectIsInstance(weapon) then
        return false
    end
    bw_nativeRumble(0.85, 0.45, 200); core.sendGlobalEvent('BodyWeakpoints_Disarm', {
        player = self.object,
        weapon = weapon,
    })
    return true
end

local function pm_getCompactBounds(actor)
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

local function pm_intersectRayAABBP(origin, dir, bMin, bMax)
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
    local hx, hy, height = pm_getCompactBounds(self)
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
            local _, _, atkHeight = pm_getCompactBounds(atk)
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
                local boxHit = pm_intersectRayAABBP(eyePos, aimDir, bMin, bMax)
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
        local signedLateral = rightVec:dot(hitOffset)
        local lateralDist = math.abs(signedLateral)
        local forwardDist = fwdVec:dot(hitOffset)
        local armSide = (signedLateral < 0) and 'leftarm' or 'rightarm'

        if isQuadruped then
            if zRatio < 0.30 then
                return 'legs', 'legs'
            elseif forwardDist >= (halfWidth * 0.65) and zRatio >= 0.35 then
                return 'head', 'head'
            elseif lateralDist >= (halfWidth * 0.52) then
                return 'arm', armSide
            end
            return 'torso', 'torso'
        else
            if zRatio >= 0.68 then
                return 'head', 'head'
            elseif zRatio <= 0.45 then
                return 'legs', 'legs'
            elseif zRatio > 0.45 and zRatio <= 0.56 and (lateralDist >= (10.5 * math.max(0.5, self.scale or 1.0)) or forwardDist >= (8.5 * math.max(0.5, self.scale or 1.0))) then
                local handSide = (forwardDist >= (8.5 * math.max(0.5, self.scale or 1.0)) and lateralDist < (8.0 * math.max(0.5, self.scale or 1.0))) and 'rightarm' or armSide
                return 'arm', handSide
            end
            return 'torso', 'torso'
        end
    end

    return 'torso', 'torso'
end

-- === SYMMETRICAL NPC KINETIC COMBAT RULES, 0.4s DAGGER CHARGE GATE & 45% MAX HP CAP (v1.1.0) ===
local PM_DAGGER_MIN_HOLD_SECONDS = 0.40
local pm_npcLastSwingTimes = {}

local function pm_isNPCOrCreature(actor)
    if not actor or not actor:isValid() then return false end
    return types.NPC.objectIsInstance(actor) or types.Creature.objectIsInstance(actor)
end

local function pm_isDaggerTag(wType, wTag)
    if wType ~= types.Weapon.TYPE.ShortBladeOneHand or not wTag then return false end
    return string.find(wTag, "dagger", 1, true) ~= nil
        or string.find(wTag, "dirk", 1, true) ~= nil
        or string.find(wTag, "stiletto", 1, true) ~= nil
        or string.find(wTag, "knife", 1, true) ~= nil
        or string.find(wTag, "shank", 1, true) ~= nil
        or string.find(wTag, "tanto", 1, true) ~= nil
end

local function pm_getWeaponInfo(actor)
    if not actor or not actor:isValid() then return nil, nil end
    if not types.NPC.objectIsInstance(actor) and not types.Player.objectIsInstance(actor) then
        return nil, nil
    end
    local eq = types.Actor.getEquipment(actor)
    local w = eq and eq[types.Actor.EQUIPMENT_SLOT.CarriedRight]
    if not w or not w:isValid() or not types.Weapon.objectIsInstance(w) then return nil, nil end
    local rec = types.Weapon.record(w)
    if not rec then return nil, nil end
    local idLower = string.lower((rec.id or "") .. " " .. (rec.name or ""))
    return rec.type, idLower
end

local function pm_isNpcDaggerChargeValid(attacker)
    if not attacker or not types.NPC.objectIsInstance(attacker) then return false end
    local now = core.getSimulationTime()
    local lastT = pm_npcLastSwingTimes[attacker.id]
    pm_npcLastSwingTimes[attacker.id] = now
    if not lastT then return false end
    return (now - lastT) >= PM_DAGGER_MIN_HOLD_SECONDS
end

local function pm_playerHasShield()
    local eq = types.Actor.getEquipment(self)
    local s = eq and eq[types.Actor.EQUIPMENT_SLOT.CarriedLeft]
    return s ~= nil and s:isValid() and types.Armor.objectIsInstance(s)
end

local function pm_playerHasAnyBodyArmor()
    local eq = types.Actor.getEquipment(self)
    if not eq then return false end
    for slot, item in pairs(eq) do
        if item and item:isValid() and types.Armor.objectIsInstance(item) and slot ~= types.Actor.EQUIPMENT_SLOT.CarriedLeft then
            return true
        end
    end
    return false
end

local function pm_chipPlayerArmor(multiplier)
    local eq = types.Actor.getEquipment(self)
    if not eq then return end
    for _, item in pairs(eq) do
        if item and item:isValid() and types.Armor.objectIsInstance(item) then
            pcall(function()
                local data = types.Item.itemData(item)
                if data and data.condition and data.condition > 0 then
                    data.condition = math.max(0, math.floor(data.condition * multiplier))
                end
            end)
        end
    end
end

local function pm_applyIncomingKineticRulesAndCap(attack)
    if not attack or not attack.damage or not attack.damage.health or attack.damage.health <= 0 then return end
    local attacker = attack.attacker
    if not pm_isNPCOrCreature(attacker) then return end

    local wType, wTag = pm_getWeaponInfo(attacker)
    if wType then
        local isStaff  = (wType == types.Weapon.TYPE.BluntTwoWide) or (wTag and string.find(wTag, "staff", 1, true) ~= nil)
        local isDagger = pm_isDaggerTag(wType, wTag)

        if wType == types.Weapon.TYPE.SpearTwoWide or (isDagger and pm_isNpcDaggerChargeValid(attacker)) then
            local penBonus = 1.15
            if pm_playerHasShield() then
                penBonus = penBonus + 0.15
            elseif not pm_playerHasAnyBodyArmor() then
                penBonus = penBonus + 0.20
            end
            attack.damage.health = attack.damage.health * penBonus
        elseif isStaff then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + 8
        elseif wType == types.Weapon.TYPE.BluntOneHand then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + 4
            pm_chipPlayerArmor(0.85)
        end
    end

    local health = types.Actor.stats.dynamic.health(self)
    local maxHp = math.max(1, (health and health.base) or 1)
    local hitCap = maxHp * 0.45
    if attack.damage.health > hitCap then
        attack.damage.health = hitCap
    end
end
-- === END SYMMETRICAL NPC KINETIC COMBAT RULES ===
local pm_lastParryTrigger = -100
local pm_wasParryInput = false
local pm_wasWeaponReady = false

local function pm_isNGardeActivePlayer()
    return (I and (I.NGarde ~= nil or I.ngarde ~= nil))
        or (core.contentFiles and (core.contentFiles.has("ngarde.omwscripts") or core.contentFiles.has("NGarde.omwscripts") or core.contentFiles.has("ngarde.esp") or core.contentFiles.has("NGarde.esp")))
end

local function pm_isPatientDefenseActivePlayer()
    return (I and (I.PatientDefense ~= nil or I.patientdefense ~= nil))
        or (core.contentFiles and (core.contentFiles.has("patientdefense.omwscripts") or core.contentFiles.has("PatientDefense.omwscripts")))
end

local function pm_tryTimedParry(attack)
    if pm_isNGardeActivePlayer() then return false end
    if not attack or not attack.attacker or not attack.damage or not attack.damage.health or attack.damage.health <= 0 then return false end
    if attack.sourceType and attack.sourceType ~= I.Combat.ATTACK_SOURCE_TYPES.Melee then return false end
    local now = core.getSimulationTime()
    if (now - pm_lastParryTrigger) > 0.28 then return false end
    local eq = types.Actor.getEquipment(self)
    local hasWeapon = eq and eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] ~= nil
    if not hasWeapon and not pm_playerHasShield() then return false end
    local dx = attack.attacker.position.x - self.position.x
    local dy = attack.attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= 0.001 then return false end
    local yaw = self.rotation:getYaw()
    local dot = (dx * math.sin(yaw) + dy * math.cos(yaw)) / dist
    if dot < 0.42 then return false end
    pm_lastParryTrigger = -100
    attack.damage.health = math.max(0, math.floor(attack.damage.health * 0.15))
    attack.attacker:sendEvent('WeaponCleave_Parried', { fatigueDrain = 22 })
    self:sendEvent('WeaponCleave_GrantRiposte', { duration = 1.6 })
    bw_nativeRumble(0.85, 0.95, 110)
    if I.OpenMWNative and (I.OpenMWNative.version or 0) >= 12 and I.OpenMWNative.spawnPhysicsBody then
        local p = self.position
        I.OpenMWNative.spawnPhysicsBody("pam_parry", p.x, p.y, p.z + 105, math.sin(yaw) * 540, math.cos(yaw) * 540, 190, -820, p.z)
    end
    bw_showMessage(L('parry_riposte'))
    return true
end

local pm_rearExposureUntil = 0
local pm_rearExposureAttackerId = nil

local ROGUE_ARCHETYPES = { "assassin", "thief", "rogue", "nightblade", "agent", "acrobat", "morag", "brotherhood", "smuggler" }

local function pm_isRogueOrAssassinNpc(npc)
    if not npc or not npc:isValid() or not types.NPC.objectIsInstance(npc) then return false end
    local okR, rec = pcall(types.NPC.record, npc)
    if not okR or not rec then return false end
    local hay = string.lower((rec.class or "") .. " " .. (rec.name or "") .. " " .. (rec.id or ""))
    for _, kw in ipairs(ROGUE_ARCHETYPES) do
        if string.find(hay, kw, 1, true) ~= nil then return true end
    end
    return false
end

local function pm_isOneHandBladedWeapon(weapon)
    if not weapon or not weapon:isValid() or not types.Weapon.objectIsInstance(weapon) then return false end
    local okW, rec = pcall(types.Weapon.record, weapon)
    if not okW or not rec then return false end
    local wt = rec.type
    return wt == types.Weapon.TYPE.ShortBladeOneHand
        or wt == types.Weapon.TYPE.LongBladeOneHand
        or wt == types.Weapon.TYPE.AxeOneHand
end

local function pm_isOneHandMelee(weapon)
    if not weapon or not weapon:isValid() or not types.Weapon.objectIsInstance(weapon) then return false end
    local okW, rec = pcall(types.Weapon.record, weapon)
    if not okW or not rec then return false end
    local wt = rec.type
    return wt == types.Weapon.TYPE.ShortBladeOneHand
        or wt == types.Weapon.TYPE.LongBladeOneHand
        or wt == types.Weapon.TYPE.BluntOneHand
        or wt == types.Weapon.TYPE.AxeOneHand
end

local CLAW_CREATURE_KEYWORDS = {
    "clannfear", "scamp", "nix", "kagouti", "alit", "rat", "wolf", "bear",
    "spriggan", "werewolf", "cliff", "dreugh", "stalker", "shadow", "hound",
    "durzog", "riekling", "goblin", "ghoul", "bonewalker", "daedroth", "hunger"
}

local function pm_isClawOrBladedCreature(creature, atkWep)
    if not creature or not creature:isValid() or not types.Creature.objectIsInstance(creature) then return false end
    if pm_isOneHandBladedWeapon(atkWep) then return true end
    if atkWep then return false end
    local okC, rec = pcall(types.Creature.record, creature)
    if not okC or not rec then return false end
    local hay = string.lower((rec.name or "") .. " " .. (rec.id or ""))
    for _, kw in ipairs(CLAW_CREATURE_KEYWORDS) do
        if string.find(hay, kw, 1, true) ~= nil then return true end
    end
    return false
end

local function pm_tryAssassinBackstab(attack, fwdDot)
    if not getOpt(secGeneral, 'assassinBackstabEnabled', true) then return end
    if not attack or not attack.attacker or not attack.attacker:isValid() then return end
    local okEq, eqWep = pcall(types.Actor.getEquipment, attack.attacker, types.Actor.EQUIPMENT_SLOT.CarriedRight)
    local atkWep = attack.weapon or (okEq and eqWep or nil)
    local eligible = (pm_isRogueOrAssassinNpc(attack.attacker) and pm_isOneHandMelee(atkWep))
                  or pm_isClawOrBladedCreature(attack.attacker, atkWep)
    if not eligible then return end

    local now = core.getSimulationTime()
    local isRearHit = (fwdDot ~= nil and fwdDot < -0.35)
    local inWindow = (pm_rearExposureUntil > now and pm_rearExposureAttackerId == attack.attacker.id)

    if isRearHit then
        pm_rearExposureUntil = now + 1.0
        pm_rearExposureAttackerId = attack.attacker.id
    end

    if isRearHit or inWindow then
        attack.damage.health = attack.damage.health * 2.0
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 18
        pcall(core.sound.playSound3d, 'Critical Damage', self, { volume = 0.90, pitch = 1.08 })
        bw_showMessage('Backstabbed!')
    end
end

local function pm_applyFootworkExposure(attack)
    if not attack or not attack.attacker or not attack.attacker:isValid() then return end
    local dx = attack.attacker.position.x - self.position.x
    local dy = attack.attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local fwdDot = nil
    if dist > 0 then
        local yaw = self.rotation:getYaw()
        fwdDot = (math.sin(yaw) * (dx / dist)) + (math.cos(yaw) * (dy / dist))
    end

    pm_tryAssassinBackstab(attack, fwdDot)

    if not getOpt(secGeneral, 'footworkExposureEnabled', true) then return end
    local moveY = (self.controls and self.controls.movement) or 0
    if moveY < -0.15 then
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 10
    end
    if fwdDot ~= nil and fwdDot < 0.25 then
        attack.damage.fatigue = (attack.damage.fatigue or 0) + 14
    end
end
local pm_lastShieldBashTime = -100
local pm_wasAirborne = false
local pm_breathPhase = 0.0
local pm_lastBreathSoundTime = -100
local pm_slotLastCondition = {}

local function pm_tryShieldBash()
    local nowB = core.getSimulationTime()
    if (nowB - pm_lastShieldBashTime) < 0.65 then return false end
    local fat = types.Actor.stats.dynamic.fatigue(self)
    if fat and fat.current < 10 then return false end
    pm_lastShieldBashTime = nowB
    if fat then fat.current = math.max(0, fat.current - 12) end

    pcall(animation.playBlended, self, 'shield', {
        priority = animation.PRIORITY.Weapon + 2,
        speed = 2.4,
        loops = 1,
        startKey = 'block start',
        stopKey = 'block stop',
        autoDisable = false,
    })
    pcall(ambient.playSound, 'SwishM', { volume = 0.85, pitch = 0.88 })

    local pSh = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
    local shRec = (pSh and pSh:isValid() and types.Armor.objectIsInstance(pSh)) and types.Armor.record(pSh) or nil
    local shWt = (shRec and shRec.weight) or 10.0
    local blkSkill = (types.NPC and types.NPC.stats and types.NPC.stats.skills and types.NPC.stats.skills.block(self).modified) or 25
    local stamDrain = math.floor(18 + (blkSkill * 0.12) + (shWt * 0.35) + 0.5)
    local poiseDmg = math.floor(24 + (shWt * 0.50) + 0.5)

    local yaw = self.rotation:getYaw()
    local fwdX, fwdY = math.sin(yaw), math.cos(yaw)
    local myPos = self.position
    local hitAny = false
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act:isValid() and not types.Actor.isDead(act) then
            local dx = act.position.x - myPos.x
            local dy = act.position.y - myPos.y
            local dz = math.abs(act.position.z - myPos.z)
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist > 0.01 and dist <= 112.0 and dz <= 95.0 then
                local dot = (dx * fwdX + dy * fwdY) / dist
                if dot >= 0.62 then
                    hitAny = true
                    act:sendEvent('PM_HandleShove', {
                        attacker = self.object,
                        pushDist = 38,
                        poiseDamage = poiseDmg,
                    })
                    act:sendEvent('WeaponCleave_Parried', { fatigueDrain = stamDrain })
                    local fxPos = act.position + util.vector3(0, 0, 88)
                    core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'shield_skim', sparks = true, hitstop = true })
                end
            end
        end
    end
    if hitAny then
        pcall(ambient.playSound, 'Heavy Armor Hit', { volume = 0.95, pitch = 0.94 })
        bw_nativeRumble(0.85, 0.95, 115)
        bw_glancePitch = -0.025
        if camera and camera.setExtraPitch then camera.setExtraPitch(bw_glancePitch) end
    end
    return true
end
local pm_shieldRaiseActive = false
local pm_shieldRaiseTimer = 0.0
local pm_nextShieldRaiseAllowedAt = 0
local pm_shieldRaiseSpeedAnchor = 0
local pm_lastShieldBlockTime = -100
local pm_lastShieldBlockAttackerId = nil
local pm_shieldGuardBrokenUntil = 0

pcall(function()
    if input and input.registerAction then
        input.registerAction({
            key = 'PM_ShieldRaise',
            type = input.ACTION_TYPE.Boolean,
            l10n = 'PrecisionAndMomentum',
            name = 'Active Shield Raise',
            description = 'Hold to raise and hold your equipped shield up in guard stance.',
            defaultValue = false,
        })
    end
end)

local function pm_isShieldRaisePressed()
    if input and input.getBooleanActionValue then
        local okA, val = pcall(input.getBooleanActionValue, 'PM_ShieldRaise')
        if okA and val then return true end
    end
    if input and input.isKeyPressed and input.KEY and input.KEY.V and input.isKeyPressed(input.KEY.V) then
        return true
    end
    return false
end

local function bw_isCantTouchThisActive()
    return (I and (I.CantTouchThis ~= nil or I.cantouchthis ~= nil))
        or (core.contentFiles and (core.contentFiles.has('cantouchthis.omwscripts') or core.contentFiles.has('CantTouchThis.omwscripts')))
end
local function bw_isNGardeActive()
    return (I and (I.NGarde ~= nil or I.ngarde ~= nil))
        or (core.contentFiles and (core.contentFiles.has('ngarde.omwscripts') or core.contentFiles.has('NGarde.omwscripts') or core.contentFiles.has('ngarde.esp') or core.contentFiles.has('NGarde.esp')))
end

local function pm_updateOblivionShieldRaise(dt)
    local hasShield = pm_playerHasShield()
    local rightEq = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
    local has1HWeapon = (rightEq ~= nil and rightEq:isValid())
    local inWeapon = (types.Actor.getStance(self) == types.Actor.STANCE.Weapon)
    local isAttacking = input.isActionPressed(input.ACTION.Use)
    local nowR = core.getSimulationTime()
    local guardBroken = (nowR < (pm_shieldGuardBrokenUntil or 0))
    local raiseOnCooldown = (not pm_shieldRaiseActive) and (nowR < (pm_nextShieldRaiseAllowedAt or 0))
    if pm_shieldRaiseActive and isAttacking and hasShield and has1HWeapon and inWeapon and (not guardBroken) and (not bw_isNGardeActive()) then
        pm_tryShieldBash()
        isAttacking = false
    end
    local isMounted = (I and (I.DevilishHorseRiding ~= nil or I.DevilishGuarRiding ~= nil) and types.Actor.isOnGround and (types.Actor.isOnGround(self) == false) and math.abs((self.controls and self.controls.movement) or 0) > 0.1)
    local wantRaise = hasShield and has1HWeapon and inWeapon and (not isAttacking) and (not guardBroken) and (not raiseOnCooldown) and (not isMounted) and pm_isShieldRaisePressed()

    if wantRaise then
        if types.Actor.getStance(self) == types.Actor.STANCE.Nothing then
            pcall(types.Actor.setStance, self, types.Actor.STANCE.Weapon)
        end
        if not pm_shieldRaiseActive then
            pm_shieldRaiseActive = true
            pm_shieldRaiseTimer = 0.0
            pcall(animation.playBlended, self, 'shield', {
                priority = animation.PRIORITY.Weapon + 1,
                speed = 1.8,
                loops = 1,
                startKey = 'block start',
                stopKey = 'block stop',
                autoDisable = false,
            })
        else
            pm_shieldRaiseTimer = pm_shieldRaiseTimer + math.max(0, dt or 0)
            if pm_shieldRaiseTimer >= 0.075 then
                pcall(animation.setSpeed, self, 'shield', 0.0)
            end
        end
    else
        if pm_shieldRaiseActive then
            pm_shieldRaiseActive = false
            pm_shieldRaiseTimer = 0.0
            pm_nextShieldRaiseAllowedAt = core.getSimulationTime() + 1.0
            pcall(animation.cancel, self, 'shield')
        end
        if pm_shieldRaiseSpeedAnchor > 0 then
            local spd = types.Actor.stats and types.Actor.stats.attributes and types.Actor.stats.attributes.speed(self)
            if spd then spd.modifier = (spd.modifier or 0) + pm_shieldRaiseSpeedAnchor end
            pm_shieldRaiseSpeedAnchor = 0
        end
        if pm_visualShieldActive then
            pm_visualShieldActive = false
            core.sendGlobalEvent('PM_SyncVisualShieldMesh', { enable = false })
        end
        if pm_unarmedDummyActive then
            pm_unarmedDummyActive = false
            local eq = types.Actor.getEquipment(self)
            local curR = eq[types.Actor.EQUIPMENT_SLOT.CarriedRight]
            if curR and curR:isValid() and types.Weapon.objectIsInstance(curR) and (types.Weapon.record(curR).name == 'Shield Brace') then
                eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] = nil
                pcall(types.Actor.setEquipment, self, eq)
            end
            core.sendGlobalEvent('PM_SetUnarmedShieldDummy', { target = self.object, enable = false })
        end
    end
    pm_wasShieldRaisePressed = wantRaise
end
local pm_shieldMeshBoxCache = {}
local function pm_getShieldMeshHitbox(pShield, shRec)
    local recId = string.lower(tostring(pShield.recordId or ''))
    if recId ~= '' and pm_shieldMeshBoxCache[recId] then
        return pm_shieldMeshBoxCache[recId]
    end
    local wMesh, hMesh = 22.0, 28.0
    if pShield.getBoundingBox then
        local okB, box = pcall(function() return pShield:getBoundingBox() end)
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
    local heightNorm = math.max(0.0, math.min(1.0, (hMesh - 14.0) / 38.0))
    local out = {
        minDot = isTower and 0.34 or (isBuckler and 0.62 or (0.60 - widthNorm * 0.24)),
        levelPitchMax = isTower and 0.44 or (isBuckler and 0.26 or (0.28 + heightNorm * 0.16)),
        edgePitchThresh = isTower and 0.11 or (isBuckler and 0.19 or (0.18 - heightNorm * 0.06)),
        stamMult = isTower and 1.15 or (isBuckler and 0.80 or 1.0),
        plateRadius = math.max(16.0, wMesh),
    }
    if recId ~= '' then pm_shieldMeshBoxCache[recId] = out end
    return out
end

local pm_awardShieldBlockXP
local function bw_reportDevIncoming(label, zone, fwdDot, pitch, pos)
    local bSec = storage.playerSection('SettingsKineticBeta')
    if not (bSec and bSec:get('enableDevHitCoords') == true) then return end
    local px = pos and string.format("%.1f", pos.x) or "0.0"
    local py = pos and string.format("%.1f", pos.y) or "0.0"
    local pz = pos and string.format("%.1f", pos.z) or "0.0"
    local msg = string.format("[DEV INCOMING] %s | Zone=%s | fwdDot=%.2f | Pitch=%.2f | XYZ=(%s, %s, %s)",
        tostring(label), string.upper(tostring(zone or "?")), tonumber(fwdDot or 0), tonumber(pitch or 0), px, py, pz
    )
    ui.showMessage(msg)
    print(msg)
end


local function pm_tryDirectionalShieldBlock(attack, zone)
    if not pm_shieldRaiseActive then return false end
    if not attack or not attack.attacker or not attack.attacker:isValid() then return false end
    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Magic then return false end
    if types.Actor.getStance(self) ~= types.Actor.STANCE.Weapon then return false end
    local rightEq = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
    if not rightEq or not rightEq:isValid() then return false end

    local pShield = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
    if not pShield or not pShield:isValid() or not types.Armor.objectIsInstance(pShield) then return false end
    local shRec = types.Armor.record(pShield)
    if not shRec or shRec.type ~= types.Armor.TYPE.Shield then return false end

    local shBox = pm_getShieldMeshHitbox(pShield, shRec)

    -- Horizontal shield mesh coverage arc
    local dx = attack.attacker.position.x - self.position.x
    local dy = attack.attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= 0.001 then return false end
    local yaw = self.rotation:getYaw()
    local fwdDot = (dx * math.sin(yaw) + dy * math.cos(yaw)) / dist
    local isInnerFaceClose = (dist <= (shBox.plateRadius + 24.0) and fwdDot >= 0.35)
    local effMinDot = isInnerFaceClose and 0.35 or (pm_shieldRaiseActive and 0.55 or shBox.minDot)
    if fwdDot < effMinDot then return false end

    -- Strict vertical shield mesh pitch matching (even when holding V, un-aimed head/leg hits still land)
    if not pm_shieldRaiseActive then
        local pitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0
        local aimedMatch = false
        if zone == 'head' then
            aimedMatch = (pitch <= 0.14)
        elseif zone == 'legs' then
            aimedMatch = (pitch >= shBox.edgePitchThresh)
        else
            aimedMatch = (pitch >= -shBox.levelPitchMax and pitch <= shBox.levelPitchMax)
        end
        if not aimedMatch then return false end
    end

    local now = core.getSimulationTime()
    if now < (pm_shieldGuardBrokenUntil or 0) then
        return false
    end
    local atkId = attack.attacker.id
    if (now - (pm_lastShieldBlockTime or -100)) <= 0.35 and pm_lastShieldBlockAttackerId ~= nil and pm_lastShieldBlockAttackerId ~= atkId then
        -- Second attacker struck simultaneously while shield was occupied: break player guard & poise!
        pm_shieldGuardBrokenUntil = now + 0.90
        pm_lastShieldBlockTime = -100
        pm_lastShieldBlockAttackerId = nil
        pm_shieldRaiseActive = false
        pm_shieldRaiseTimer = 0.0
        pcall(animation.cancel, self, 'shield')
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        local fat = types.Actor.stats.dynamic.fatigue(self)
        if fat then fat.current = math.max(0, fat.current - 24) end
        local fxPos = self.position + util.vector3(math.sin(yaw) * (shBox.plateRadius + 10.0), math.cos(yaw) * (shBox.plateRadius + 10.0), 94)
        core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'poise_break', sparks = true, hitstop = true })
        pcall(ambient.playSound, 'Heavy Armor Hit', { volume = 0.95, pitch = 0.82 })
        bw_nativeRumble(0.95, 1.0, 180)
        bw_glancePitch = 0.032
        bw_glanceRoll = 0.028
        if camera and camera.setExtraPitch and camera.setExtraRoll then
            camera.setExtraPitch(bw_glancePitch)
            camera.setExtraRoll(bw_glanceRoll)
        end
        return false
    end
    pm_lastShieldBlockTime = now
    pm_lastShieldBlockAttackerId = atkId

    local blkSkill = (types.NPC and types.NPC.stats and types.NPC.stats.skills and types.NPC.stats.skills.block(self).modified) or 25
    local pitch = (camera and camera.getPitch and camera.getPitch()) or self.rotation:getPitch() or 0
    local isRanged = (attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Ranged) or (attack.ammo ~= nil)
    if not isRanged and attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
        local wt = types.Weapon.record(attack.weapon).type
        isRanged = (wt == types.Weapon.TYPE.MarksmanBow or wt == types.Weapon.TYPE.MarksmanCrossbow or wt == types.Weapon.TYPE.MarksmanThrown)
    end

    -- Top-rim overhead skim when an enemy hits the upper rim of the shield without full overhead pitch cover
    local isTopRimSkim = false
    if zone == 'head' then
        if pm_shieldRaiseActive then
            isTopRimSkim = (pitch > 0.15)
        else
            isTopRimSkim = (pitch > -shBox.edgePitchThresh and pitch <= 0.14)
        end
    end

    -- Outer side-rim skim when an attack clips the outer 0.08 edge of the shield plate
    local isSideRimSkim = (not isInnerFaceClose) and (fwdDot < (effMinDot + 0.08))

    if isTopRimSkim or isSideRimSkim then
        local rawDmg = (attack.damage and attack.damage.health) or 10
        local slipFrac = isTopRimSkim and math.max(0.20, 0.50 - (blkSkill * 0.003)) or 0.25
        if attack.damage then
            attack.damage.health = math.max(2, math.floor(rawDmg * slipFrac + 0.5))
            attack.damage.fatigue = math.max(2, math.floor((attack.damage.fatigue or 6) * 0.5))
        end
        if not pm_shieldRaiseActive then
            pcall(animation.cancel, self, 'shield')
        end
        local rimZ = isTopRimSkim and 118 or 88
        local fxPos = self.position + util.vector3(math.sin(yaw) * (shBox.plateRadius + 10.0), math.cos(yaw) * (shBox.plateRadius + 10.0), rimZ)
        core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'shield_skim', sparks = true, hitstop = false })
        bw_reportDevIncoming(isTopRimSkim and 'SHIELD TOP-RIM SKIM' or 'SHIELD SIDE-RIM SKIM', zone, fwdDot, pitch, fxPos)
        pcall(ambient.playSound, 'Light Armor Hit', { volume = 0.85, pitch = 1.22 })
        bw_nativeRumble(0.40, 0.50, 70)
        return true
    end

    -- 90% max block rate (10% slip-through) passively at 70-100+ skill; 100% within aimed shield box when actively holding V
    local fat = types.Actor.stats.dynamic.fatigue(self)
    local fatRatio = (fat and fat.base and fat.base > 0) and math.max(0.25, math.min(1.0, fat.current / fat.base)) or 1.0
    local shAR = shRec.baseArmor or 15
    local rawChance = (blkSkill >= 70) and 90.0 or math.min(90.0, (30.0 + (blkSkill * 0.85) + (shAR * 0.10)) * (0.70 + 0.30 * fatRatio))
    local blockChance = pm_shieldRaiseActive and 100.0 or math.max(25.0, math.min(90.0, rawChance))
    if (math.random() * 100.0) > blockChance then
        return false
    end

    local isRanged = (attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Ranged) or (attack.ammo ~= nil)
    if not isRanged and attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
        local wt = types.Weapon.record(attack.weapon).type
        isRanged = (wt == types.Weapon.TYPE.MarksmanBow or wt == types.Weapon.TYPE.MarksmanCrossbow or wt == types.Weapon.TYPE.MarksmanThrown)
    end

    local rawDmg = (attack.damage and attack.damage.health) or 10
    local ngardeMult = bw_isNGardeActive() and 0.65 or 1.0
    local activeStamMult = (pm_shieldRaiseActive and 0.70 or 1.0) * ngardeMult
    local stamCost = math.max(2, math.floor(rawDmg * math.max(0.25, 0.85 - (blkSkill * 0.005)) * shBox.stamMult * activeStamMult + 0.5))
    if fat then
        fat.current = math.max(0, fat.current - stamCost)
    end

    attack.successful = false
    if attack.damage then
        attack.damage.health = 0
        attack.damage.fatigue = 0
    end

    if pm_shieldRaiseActive then
        pm_awardShieldBlockXP(1.0)
    elseif not bw_isNGardeActive() then
        pcall(animation.cancel, self, 'shield')
    end
    local blockZ = (zone == 'head') and 118 or ((zone == 'legs') and 42 or 88)
    local fxPos = self.position + util.vector3(math.sin(yaw) * (shBox.plateRadius + 10.0), math.cos(yaw) * (shBox.plateRadius + 10.0), blockZ)
    core.sendGlobalEvent('PM_KineticFX', { pos = fxPos, fxType = 'shield_skim', sparks = true, hitstop = false })
    bw_reportDevIncoming(pm_shieldRaiseActive and 'V-SHIELD BLOCK' or 'PASSIVE SHIELD BLOCK', zone, fwdDot, pitch, fxPos)
    if not bw_isCantTouchThisActive() then pcall(ambient.playSound, isRanged and 'Light Armor Hit' or 'Heavy Armor Hit', { volume = 0.85, pitch = isRanged and 1.25 or 1.05 }) end
    bw_nativeRumble(0.55, 0.65, 85)
    bw_glancePitch = (zone == 'head') and -0.020 or -0.012
    bw_glanceRoll = 0.018
    if camera and camera.setExtraPitch and camera.setExtraRoll then
        camera.setExtraPitch(bw_glancePitch)
        camera.setExtraRoll(bw_glanceRoll)
    end
    return true
end
pm_awardShieldBlockXP = function(mult)
    if I and I.SkillProgression and I.SkillProgression.skillUsed then
        local useType = (I.SkillProgression.SKILL_USE_TYPES and I.SkillProgression.SKILL_USE_TYPES.Block_Success) or 0
        -- Tuned Block progression: 0.85 XP per active V guard block, 1.35 XP per timed parry (~55-65% slower than vanilla 2.5)
        local gain = 0.85 * (mult or 1.0)
        pcall(I.SkillProgression.skillUsed, 'block', { skillGain = gain, useType = useType })
    end
end

local function pm_restoreVanillaBlockedDamage(attack)
    if not attack or not attack.attacker or not attack.attacker:isValid() then return end
    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Magic then return end
    local estDmg = 10
    if attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
        local wRec = types.Weapon.record(attack.weapon)
        if wRec then
            local cAvg = ((wRec.chopMinDamage or 4) + (wRec.chopMaxDamage or 8)) * 0.5
            local sAvg = ((wRec.slashMinDamage or 4) + (wRec.slashMaxDamage or 8)) * 0.5
            local tAvg = ((wRec.thrustMinDamage or 4) + (wRec.thrustMaxDamage or 8)) * 0.5
            estDmg = math.max(5, math.floor(math.max(cAvg, sAvg, tAvg) + 0.5))
        end
    elseif types.Creature.objectIsInstance(attack.attacker) then
        local cRec = types.Creature.record(attack.attacker)
        if cRec and cRec.attack then
            estDmg = math.max(6, math.floor(((cRec.attack[1] or 6) + (cRec.attack[2] or 12)) * 0.5))
        end
    end
    if not attack.damage then attack.damage = {} end
    attack.damage.health = estDmg
    attack.damage.fatigue = math.max(attack.damage.fatigue or 0, 6)
end

local function onHit(attack)
    if not attack or attack.successful == false then return end
    if not getOpt(secGeneral, 'masterModEnabled', true) then return end
    if pm_playerHasShield() and ((not attack.damage) or (attack.damage.health or 0) <= 0) then
        pm_restoreVanillaBlockedDamage(attack)
        if not pm_shieldRaiseActive and not bw_isNGardeActive() then pcall(animation.cancel, self, 'shield') end
    end
    if not attack.isWeaponCleave and attack.damage and attack.damage.health and attack.damage.health > 0 then bw_nativeRumble(math.min(1.0, 0.20 + attack.damage.health/60.0), math.min(1.0, 0.30 + attack.damage.health/50.0), 95) end
    if attack and attack.isWeaponCleave then return end
    if pm_arrowDeflect.tryDeflect(attack, bw_showMessage, bw_nativeRumble) then return end
    pm_tryTimedParry(attack)
    pm_applyIncomingKineticRulesAndCap(attack)
    if not getOpt(secGeneral, 'enabled', true) then return end
    if not attack.damage or not attack.damage.health or attack.damage.health <= 0 then
        return
    end

    if attack.sourceType == I.Combat.ATTACK_SOURCE_TYPES.Magic then
        local mZone = resolveBodyZone(attack)
        if headLockoutSwings > 0 then
            headLockoutSwings = headLockoutSwings - 1
            if mZone == 'head' then mZone = 'torso' end
        end
        if mZone == 'head' then
            headLockoutSwings = math.max(0, math.floor(getOpt(secDebuffs, 'headSwingLockout', 2) + 0.5))
            local rawHeadMultP = getOpt(secDebuffs, 'headDmgMult', 1.75)
            attack.damage.health = attack.damage.health * rawHeadMultP
        end
        if pm_isNPCOrCreature(attack.attacker) then
            local hpCapStat = types.Actor.stats.dynamic.health(self)
            local hitCap = math.max(1, (hpCapStat and hpCapStat.base) or 1) * 0.45
            if attack.damage.health > hitCap then attack.damage.health = hitCap end
        end
        return
    end

    pm_applyFootworkExposure(attack)
    local zone, subZone = resolveBodyZone(attack)
    if pm_tryDirectionalShieldBlock(attack, zone) then
        return
    end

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
        headLockoutSwings = math.max(0, math.floor(getOpt(secDebuffs, 'headSwingLockout', 2) + 0.5))
        local rawHeadMultP = getOpt(secDebuffs, 'headDmgMult', 1.75); local helmRedP = math.min(0.60, (slotAR or 0) * 0.0075); attack.damage.health = attack.damage.health * (1.0 + ((rawHeadMultP - 1.0) * (1.0 - helmRedP)))
        attack.damage.fatigue = (attack.damage.fatigue or 0) + HEAD_FATIGUE_BONUS
    elseif zone == 'legs' then
        attack.damage.health = attack.damage.health * getOpt(secDebuffs, 'legDmgMult', 1.0)
        attack.damage.fatigue = (attack.damage.fatigue or 0) + LEGS_FATIGUE_BONUS
    end

    local arPct = getOpt(secProcs, 'slotArReduction', 15) / 100.0
    local arMitigation = slotAR * arPct
        -- Symmetrical Player Armor Denting & Unarmored Limb Trauma
    if attack and attack.successful and attack.attacker and attack.attacker:isValid() and zone then
        local dentKey = (zone == 'arm') and (subZone or 'rightarm') or zone
        local curDent = pm_playerZoneDents[dentKey] or 0
        if (slotAR or 0) >= 15 then
            local inc = (attack.damage and attack.damage.health) or 8
            if curDent > 0 and attack.damage and attack.damage.health then
                attack.damage.health = attack.damage.health + (curDent * 0.20)
            end
            pm_playerZoneDents[dentKey] = math.min((slotAR * 0.40), curDent + math.max(1, math.floor(inc * 0.18)))
            local slotMap = {
                head = types.Actor.EQUIPMENT_SLOT.Helmet,
                torso = types.Actor.EQUIPMENT_SLOT.Cuirass,
                leftarm = types.Actor.EQUIPMENT_SLOT.LeftPauldron,
                rightarm = types.Actor.EQUIPMENT_SLOT.RightPauldron,
                legs = types.Actor.EQUIPMENT_SLOT.Greaves,
            }
            local eqSlot = slotMap[dentKey]
            local eqPiece = eqSlot and types.Actor.getEquipment(self, eqSlot) or nil
            if eqPiece and eqPiece:isValid() and types.Armor.objectIsInstance(eqPiece) then
                local wearAmt = math.max(1, math.floor(inc * 0.25))
                core.sendGlobalEvent('PM_DamageArmorCondition', { item = eqPiece, wear = wearAmt })
            end
        elseif zone ~= 'torso' and math.random() <= 0.28 then
            local tKind = (zone == 'arm') and 'weapon_arm' or ((zone == 'legs') and 'leg' or 'head')
            core.sendGlobalEvent('PM_ApplyTraumaSpell', { target = self, kind = tKind, magnitude = 8, duration = 7 })
        end
    end
        -- Dark & Darker style top-rim overhead bypass when player blocks a Chop/high hit with a shield
    if attack and attack.successful and ((attack.damage and attack.damage.health) or 0) <= 0 then
        local pShield = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
        if pShield and pShield:isValid() and types.Armor.objectIsInstance(pShield) and types.Armor.record(pShield).type == types.Armor.TYPE.Shield then
            local isHighOverhead = (zone == 'head' or zone == 'legs')
            if isHighOverhead and attack.weapon and attack.weapon:isValid() and types.Weapon.objectIsInstance(attack.weapon) then
                local wR = types.Weapon.record(attack.weapon)
                local rawTop = (wR and (wR.chopMaxDamage or wR.slashMaxDamage or 12)) or 12
                local pBlk = (types.NPC and types.NPC.stats and types.NPC.stats.skills and types.NPC.stats.skills.block(self).modified) or 25
                local slipFrac = math.max(0.15, 0.50 - (pBlk * 0.003))
                if attack.damage then
                    attack.damage.health = math.max(2, math.floor(rawTop * slipFrac))
                end
                core.sendGlobalEvent('PM_KineticFX', { pos = self.position + util.vector3(0, 0, 102), fxType = 'shield_skim', sparks = true, hitstop = false })
            end
        end
    end
        -- Player Shield-on-Back Protection when sheathed or wielding 2H
    if zone == 'torso' and isBackHit and attack and attack.damage and (attack.damage.health or 0) > 0 then
        local pSh = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedLeft)
        local pWep = types.Actor.getEquipment(self, types.Actor.EQUIPMENT_SLOT.CarriedRight)
        local p2H = pWep and pWep:isValid() and types.Weapon.objectIsInstance(pWep) and (
            types.Weapon.record(pWep).type == types.Weapon.TYPE.LongBladeTwoHand or types.Weapon.record(pWep).type == types.Weapon.TYPE.AxeTwoHand
            or types.Weapon.record(pWep).type == types.Weapon.TYPE.BluntTwoWide or types.Weapon.record(pWep).type == types.Weapon.TYPE.BluntTwoClose
            or types.Weapon.record(pWep).type == types.Weapon.TYPE.SpearTwoWide)
        if pSh and pSh:isValid() and types.Armor.objectIsInstance(pSh) and types.Armor.record(pSh).type == types.Armor.TYPE.Shield
           and ((types.Actor.getStance(self) == types.Actor.STANCE.Nothing) or p2H) then
            local shArP = types.Armor.record(pSh).baseArmor or 20
            local backMitP = math.min(0.45, 0.22 + (shArP * 0.0025))
            attack.damage.health = math.max(1.0, attack.damage.health * (1.0 - backMitP))
            core.sendGlobalEvent('PM_KineticFX', { pos = self.position + util.vector3(0, 0, 86), fxType = 'shield_skim', sparks = true, hitstop = false })
        end
    end
    if (penFracP or 0) > 0 then arMitigation = arMitigation * (1.0 - penFracP) end
    if arMitigation > 0 then
        attack.damage.health = math.max(1.0, attack.damage.health - arMitigation)
    end
    if headDebuffTimer > 0 then
        attack.damage.health = attack.damage.health * 1.25
    end
    if pm_isNPCOrCreature(attack.attacker) then
        local hpCapStat = types.Actor.stats.dynamic.health(self)
        local hitCap = math.max(1, (hpCapStat and hpCapStat.base) or 1) * 0.45
        if attack.damage.health > hitCap then attack.damage.health = hitCap end
    end

    if debugMode then
        bw_showMessage(string.format('[DEBUG] Spot: %s | SlotAR: %.1f (-%.1f dmg) | HeadLock: %d',
            zone, slotAR, arMitigation, headLockoutSwings))
    end

    if zone == 'torso' then
        return
    end

    local procOk
    if zone == 'head' then
        procOk = pm_rollHeadConcussion(attack and attack.damage and attack.damage.health or 0)
    else
        procOk = rollProcSuccess(zone)
    end
    if not canTriggerWeakpointProc() or not procOk then
        bw_playGlanceFeedback(zone, false)
        return
    end

    if rollSlotArmorBlock(zone, slotAR) then
        bw_playGlanceFeedback(zone, true)
        return
    end

    recordWeakpointProc()

    if zone == 'arm' then
        if tryDisarm() then
            bw_showMessage(L('arm_disarmed'))
        else
            bw_playGlanceFeedback('arm', false)
        end
    elseif zone == 'head' then
        applyHeadDebuff(nil, false)
    elseif zone == 'legs' then
        core.sendGlobalEvent('BodyWeakpoints_RequestBurden', { player = self.object })
    end
end

I.Combat.addOnHitHandler(onHit)

local function onParryFrameUpdate()
    local st = types.Actor.getStance(self)
    local inWeapon = (st == types.Actor.STANCE.Weapon)
    local pressed = input.isActionPressed(input.ACTION.Use)
    if (inWeapon and not pm_wasWeaponReady) or (inWeapon and pressed and not pm_wasParryInput) then
        pm_lastParryTrigger = core.getSimulationTime()
    end
    pm_wasWeaponReady = inWeapon
    pm_wasParryInput = pressed
end

local debugInterface = {
    toggle = function()
        debugMode = not debugMode
        bw_showMessage('BodyWeakpoints Debug: ' .. (debugMode and 'ON' or 'OFF'))
    end,
    ar = function()
        bw_showMessage(string.format('Slot AR - Head: %.1f | Torso: %.1f | Arms: %.1f | Legs: %.1f',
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
            bw_showMessage('[DEBUG] Arm Hit - Disarmed!')
        else
            bw_showMessage('[DEBUG] Arm Hit - No weapon equipped to drop.')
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
            clearHeadDebuff(false)
            announceLoaded()
        end,

        onFrame = function(dt)
            if pm_shieldRaiseActive and self.controls then
                self.controls.movement = 0
                self.controls.sideMovement = 0
                self.controls.run = false
                self.controls.jump = false
            end
        end,
        onUpdate = function(dt)
            if (bw_glancePitch ~= 0 or bw_glanceRoll ~= 0) and camera and camera.setExtraPitch and camera.setExtraRoll then
                local decay = math.max(0, 1 - (math.max(0, dt or 0) * 16))
                bw_glancePitch = (math.abs(bw_glancePitch * decay) < 0.0005) and 0 or (bw_glancePitch * decay)
                bw_glanceRoll = (math.abs(bw_glanceRoll * decay) < 0.0005) and 0 or (bw_glanceRoll * decay)
                camera.setExtraPitch(bw_glancePitch)
                camera.setExtraRoll(bw_glanceRoll)
            end
            onParryFrameUpdate()
            pm_updateOblivionShieldRaise(dt)
            -- Heavy Plate Landing Weight, Exhaustion Breathing & Armorer Repair Dent Clearing
            local dtSafe = math.max(0, dt or 0)
            local onGround = types.Actor.isOnGround and types.Actor.isOnGround(self)
            if onGround == false then
                pm_wasAirborne = true
            elseif onGround == true and pm_wasAirborne then
                pm_wasAirborne = false
                local totalArmWt = 0
                for _, sKey in ipairs({ 'Helmet', 'Cuirass', 'LeftPauldron', 'RightPauldron', 'Greaves', 'Boots', 'CarriedLeft' }) do
                    local sl = types.Actor.EQUIPMENT_SLOT[sKey]
                    local itm = sl and types.Actor.getEquipment(self, sl) or nil
                    if itm and itm:isValid() and types.Armor.objectIsInstance(itm) then
                        totalArmWt = totalArmWt + ((types.Armor.record(itm) and types.Armor.record(itm).weight) or 0)
                    end
                end
                if totalArmWt >= 45 then
                    local landCost = math.min(7, math.max(2, math.floor((totalArmWt - 35) * 0.08)))
                    local fatL = types.Actor.stats.dynamic.fatigue(self)
                    if fatL then fatL.current = math.max(0, fatL.current - landCost) end
                end
            end

            local fatB = types.Actor.stats.dynamic.fatigue(self)
            if fatB and fatB.base and fatB.base > 0 and (fatB.current / fatB.base) < 0.20 and not types.Actor.isDead(self) then
                pm_breathPhase = pm_breathPhase + (dtSafe * 5.2)
                if camera and camera.setExtraPitch and bw_glancePitch == 0 then
                    pcall(camera.setExtraPitch, math.sin(pm_breathPhase) * 0.008)
                end
                local nowBr = core.getSimulationTime()
                if (nowBr - pm_lastBreathSoundTime) >= 3.2 then
                    pm_lastBreathSoundTime = nowBr
                    pcall(ambient.playSound, 'SwishS', { volume = 0.22, pitch = 0.65 })
                end
            end

            local repairSlots = {
                head = types.Actor.EQUIPMENT_SLOT.Helmet,
                torso = types.Actor.EQUIPMENT_SLOT.Cuirass,
                leftarm = types.Actor.EQUIPMENT_SLOT.LeftPauldron,
                rightarm = types.Actor.EQUIPMENT_SLOT.RightPauldron,
                legs = types.Actor.EQUIPMENT_SLOT.Greaves,
            }
            for zKey, sl in pairs(repairSlots) do
                local itm = sl and types.Actor.getEquipment(self, sl) or nil
                if itm and itm:isValid() and types.Item and types.Item.itemData then
                    local okD, idata = pcall(types.Item.itemData, itm)
                    local cond = (okD and idata and idata.condition) or nil
                    if cond then
                        local prevCond = pm_slotLastCondition[zKey]
                        if prevCond and cond > prevCond and (pm_playerZoneDents[zKey] or 0) > 0 then
                            pm_playerZoneDents[zKey] = 0
                        end
                        pm_slotLastCondition[zKey] = cond
                    end
                else
                    pm_slotLastCondition[zKey] = nil
                end
            end
            pm_arrowDeflect.update(dt)
            if legRootTimer > 0 then
                legRootTimer = legRootTimer - math.max(0, dt or 0)
                if legRootTimer <= 0 and appliedLegSpeedPenalty > 0 then
                    local spd = types.Actor.stats.attributes.speed(self)
                    if spd then spd.modifier = (spd.modifier or 0) + appliedLegSpeedPenalty end
                    appliedLegSpeedPenalty = 0
                end
            end
            if headDebuffTimer > 0 then
                headDebuffTimer = headDebuffTimer - math.max(0, dt or 0)
                if headDebuffTimer <= 0 then
                    headDebuffTimer = 0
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
                    clearHeadDebuff(true)
                end
            elseif pm_partialBlindActive then
                local cured = false
                local hpStat = types.Actor.stats and types.Actor.stats.dynamic and types.Actor.stats.dynamic.health(self)
                if hpStat and hpStat.current then
                    if not pm_partialBlindFloorHp or hpStat.current < pm_partialBlindFloorHp then
                        pm_partialBlindFloorHp = hpStat.current
                    elseif hpStat.current > (pm_partialBlindFloorHp + 1.5) then
                        cured = true
                    end
                end
                if not cured and core.getGameTime then
                    local curHours = core.getGameTime() / 3600.0
                    if pm_lastGameTimeHours and (curHours - pm_lastGameTimeHours) >= 0.95 then
                        cured = true
                    end
                    pm_lastGameTimeHours = curHours
                end
                if not cured and types.Actor.activeEffects then
                    for _, eff in pairs(types.Actor.activeEffects(self)) do
                        local id = tostring(eff.id or ''):lower()
                        if id:find('restorehealth', 1, true) or id:find('curecommondisease', 1, true) or id:find('almsivi', 1, true) or id:find('tribunal', 1, true) or id:find('shrine', 1, true) then
                            cured = true
                            break
                        end
                    end
                end
                if cured then
                    clearHeadDebuff(true)
                else
                    setBlindOverlay(false)
                end
            elseif (blindOverlay ~= nil and pm_lastBlindAlpha > 0) or appliedHeadIntDmg > 0 or appliedHeadAgiDmg > 0 then
                clearHeadDebuff(false)
            end
        end,

        onInactive = function()
            if pm_shieldRaiseSpeedAnchor > 0 then
                local spd = types.Actor.stats and types.Actor.stats.attributes and types.Actor.stats.attributes.speed(self)
                if spd then spd.modifier = (spd.modifier or 0) + pm_shieldRaiseSpeedAnchor end
                pm_shieldRaiseSpeedAnchor = 0
            end
            setBlindOverlay(false, true)
        end,

        onSave = function()
            return {
                headDebuffTimer = headDebuffTimer,
                appliedHeadIntDmg = appliedHeadIntDmg,
                appliedHeadAgiDmg = appliedHeadAgiDmg,
                pm_partialBlindActive = pm_partialBlindActive,
                legRootTimer = legRootTimer,
                appliedLegSpeedPenalty = appliedLegSpeedPenalty,
            }
        end,

        onLoad = function(data)
            pm_rearExposureUntil = 0
            pm_rearExposureAttackerId = nil
            setBlindOverlay(false)
            headDebuffTimer = 0
            appliedHeadIntDmg = (data and data.appliedHeadIntDmg) or 0
            appliedHeadAgiDmg = (data and data.appliedHeadAgiDmg) or 0
            pm_partialBlindActive = false
            legRootTimer = (data and data.legRootTimer) or 0
            appliedLegSpeedPenalty = (data and data.appliedLegSpeedPenalty) or 0
            if legRootTimer <= 0 and appliedLegSpeedPenalty > 0 then
                local spd = types.Actor.stats.attributes.speed(self)
                if spd then spd.modifier = (spd.modifier or 0) + appliedLegSpeedPenalty end
                appliedLegSpeedPenalty = 0
            end
            if data and data.headDebuffTimer and data.headDebuffTimer > 0 then
                applyHeadDebuff(data.headDebuffTimer, true)
            elseif pm_partialBlindActive then
                local hpStat = types.Actor.stats and types.Actor.stats.dynamic and types.Actor.stats.dynamic.health(self)
                pm_partialBlindFloorHp = hpStat and hpStat.current or nil
                pm_lastGameTimeHours = core.getGameTime and (core.getGameTime() / 3600.0) or nil
                setBlindOverlay(false)
            else
                clearHeadDebuff(false)
            end
            announceLoaded()
        end,
    },
    eventHandlers = {
        PM_ClearPlayerDents = function() pm_playerZoneDents = { head = 0, torso = 0, leftarm = 0, rightarm = 0, legs = 0 } end,
        PM_ReceiveTraumaSpell = function(data) local fat = types.Actor.stats.dynamic.fatigue(self); if fat then fat.current = math.max(0, fat.current - 16) end end,
        WeaponCleave_NpcSecondaryHit = function(data)
            if not data or not data.damage or data.damage <= 0 then return end
            local health = types.Actor.stats.dynamic.health(self)
            local maxHp = math.max(1, (health and health.base) or 1)
            local hitCap = maxHp * 0.45
            local finalDmg = math.min(data.damage, hitCap)
            if pm_isPatientDefenseActivePlayer() and I.Combat and I.Combat.onHit then
                local ok = pcall(function()
                    I.Combat.onHit({
                        attacker = data.attacker,
                        sourceType = I.Combat.ATTACK_SOURCE_TYPES.Melee,
                        isWeaponCleave = true,
                        strength = 1.0,
                        successful = true,
                        damage = { health = finalDmg },
                    })
                end)
                if ok then return end
            end
            bw_nativeRumble(0.35, 0.50, 90)
            health.current = math.max(0, health.current - finalDmg)
        end,
        BodyWeakpoints_ApplyBurden = function(data)
            local fat = types.Actor.stats.dynamic.fatigue(self)
            if fat then fat.current = math.max(0, fat.current - 28) end
            local spd = types.Actor.stats.attributes.speed(self)
            if spd and appliedLegSpeedPenalty == 0 then
                appliedLegSpeedPenalty = 45
                spd.modifier = (spd.modifier or 0) - appliedLegSpeedPenalty
            end
            legRootTimer = 3.5
            bw_showMessage(L('leg_rooted'))
        end,
        BodyWeakpoints_ApplyHeadWeakness = function(data)
            if data and data.spellId and core.magic.spells.records[data.spellId] then
                local active = types.Actor.activeSpells(self)
                if active then
                    pcall(function() active:add({ id = data.spellId, effects = { 0 }, caster = self }) end)
                end
            end
        end,
        BodyWeakpoints_Notify = function(data)
            if data and data.msg then
                bw_showMessage(data.msg)
            end
        end,
    }
}

