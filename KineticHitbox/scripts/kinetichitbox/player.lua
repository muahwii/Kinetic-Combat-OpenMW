local self = require('openmw.self')
local nearby = require('openmw.nearby')
local types = require('openmw.types')
local camera = require('openmw.camera')
local storage = require('openmw.storage')
local util = require('openmw.util')
local ui = require('openmw.ui')

local Actor, Weapon = types.Actor, types.Weapon
local settings = storage.playerSection('SettingsKineticHitbox')

local function getSetting(key, fallback)
    local val = settings:get(key)
    if val == nil then return fallback end
    return val
end

local function isTwoHandedCleaveWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return false
    end
    local rec = Weapon.record(weapon)
    if not rec then return false end
    local wt = rec.type
    return wt == Weapon.TYPE.LongBladeTwoHand
        or wt == Weapon.TYPE.BluntTwoClose
        or wt == Weapon.TYPE.BluntTwoWide
        or wt == Weapon.TYPE.AxeTwoHand
        or wt == Weapon.TYPE.SpearTwoWide
end

local function isWeaponEligible(weapon)
    if not getSetting('twoHandedOnly', true) then
        return true
    end
    return isTwoHandedCleaveWeapon(weapon)
end

local function getWeaponSkillValue(weapon)
    local skills = types.NPC.stats.skills
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return skills.handtohand(self).modified
    end
    local rec = Weapon.record(weapon)
    if not rec then return 50 end
    local wt = rec.type
    if wt == Weapon.TYPE.ShortBladeOneHand then
        return skills.shortblade(self).modified
    elseif wt == Weapon.TYPE.LongBladeOneHand or wt == Weapon.TYPE.LongBladeTwoHand then
        return skills.longblade(self).modified
    elseif wt == Weapon.TYPE.BluntOneHand or wt == Weapon.TYPE.BluntTwoClose or wt == Weapon.TYPE.BluntTwoWide then
        return skills.bluntweapon(self).modified
    elseif wt == Weapon.TYPE.AxeOneHand or wt == Weapon.TYPE.AxeTwoHand then
        return skills.axe(self).modified
    elseif wt == Weapon.TYPE.SpearTwoWide then
        return skills.spear(self).modified
    elseif wt == Weapon.TYPE.MarksmanBow or wt == Weapon.TYPE.MarksmanCrossbow or wt == Weapon.TYPE.MarksmanThrown then
        return skills.marksman(self).modified
    end
    return 50
end

local function getSafeBounds(actor)
    local ok, box = pcall(function() return actor:getBoundingBox() end)
    if ok and box and box.halfSize and box.halfSize.z > 1 then
        return box.center, box.halfSize
    end
    local pos = actor.position
    return util.vector3(pos.x, pos.y, pos.z + 62), util.vector3(24, 24, 62)
end

local function getAimHitPosition(target)
    local eyeOrigin = camera.getPosition()
    local okVec, dir = pcall(camera.viewportToWorldVector, util.vector2(0.5, 0.5))
    if not okVec or not dir then
        local yaw = camera.getYaw()
        local pitch = camera.getPitch()
        local cosP = math.cos(pitch)
        dir = util.vector3(
            math.sin(yaw) * cosP,
            math.cos(yaw) * cosP,
            -math.sin(pitch)
        )
    end

    local toTarget = target.position - eyeOrigin
    local maxDist = toTarget:length() + 180
    local rayEnd = eyeOrigin + (dir * maxDist)

    local hit = nearby.castRay(eyeOrigin, rayEnd, {
        ignore = { self },
        collisionType = nearby.COLLISION_TYPE.Actor,
    })

    if hit and hit.hit and hit.hitObject and hit.hitObject.id == target.id and hit.hitPos then
        return hit.hitPos
    end

    local center, halfSize = getSafeBounds(target)
    local tProj = math.max(0, toTarget:dot(dir))
    local closestPt = eyeOrigin + (dir * tProj)
    local minZ = center.z - halfSize.z
    local maxZ = center.z + halfSize.z

    return util.vector3(
        closestPt.x,
        closestPt.y,
        math.max(minZ, math.min(maxZ, closestPt.z))
    )
end

local function classifyHitZone(actor, hitPos, skill)
    local center, halfSize = getSafeBounds(actor)
    local minZ = center.z - halfSize.z
    local fullH = math.max(1, halfSize.z * 2)
    local relZ = (hitPos.z - minZ) / fullH

    local headThresh = getSetting('headZoneThreshold', 0.78)
    local legThresh = getSetting('legZoneThreshold', 0.42)

    local intendedZone = 'Chest'
    if relZ >= headThresh then
        intendedZone = 'Head'
    elseif relZ <= legThresh then
        intendedZone = 'Legs'
    else
        local actorYaw = actor.rotation:getYaw()
        local rightX = math.cos(actorYaw)
        local rightY = -math.sin(actorYaw)
        local toHitX = hitPos.x - actor.position.x
        local toHitY = hitPos.y - actor.position.y
        local lateral = (toHitX * rightX) + (toHitY * rightY)
        local halfWidth = math.max(12, math.min(halfSize.x, halfSize.y))

        if lateral >= (halfWidth * 0.42) then
            intendedZone = 'Arm'
        end
    end

    if getSetting('skillScaling', true) and intendedZone ~= 'Chest' then
        local precisionChance = math.min(100, math.max(20, math.floor((skill / 95) * 100)))
        if math.random(1, 100) > precisionChance then
            return 'Chest'
        end
    end

    return intendedZone
end

local function onEvaluateHitLocation(data)
    if not getSetting('enabled', true) then return end
    if not data or not data.target or not data.target:isValid() then return end

    local weapon = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not isWeaponEligible(weapon) then return end

    local skill = getWeaponSkillValue(weapon)
    local hitPos = getAimHitPosition(data.target)
    local zone = classifyHitZone(data.target, hitPos, skill)

    local wepRec = Weapon.record(weapon)
    data.target:sendEvent('KineticHitbox_ResolveZone', {
        attacker = self,
        zone = zone,
        weaponType = wepRec and wepRec.type or nil,
        baseDamage = data.baseDamage or 0,
        skill = skill,
        skillScaling = getSetting('skillScaling', true),
        headshotMult = getSetting('headshotMult', 1.50),
        concussionChance = getSetting('concussionChance', 10),
        concussionMag = getSetting('concussionMagnitude', 35),
        disarmChance = getSetting('disarmChance', 15),
        legCrippleChance = getSetting('legCrippleChance', 50),
        legBurden = getSetting('legBurden', 150),
        traumaDuration = getSetting('traumaDuration', 8),
        showPopups = getSetting('showHitPopups', true),
    })
end

local function onLoad()
    ui.showMessage('Kinetic Hitbox: Aimed Body Zones Active')
end

return {
    engineHandlers = {
        onLoad = onLoad,
        onInit = onLoad,
    },
    eventHandlers = {
        KineticHitbox_EvaluateHit = onEvaluateHitLocation,
        KineticHitbox_Feedback = function(data)
            if not data then return end
            if data.glanced then
                pcall(function() ambient.playSound('Heavy Armor Hit', { volume = 0.85, pitch = 1.32 }) end)
            end
            if data.text and getSetting('showHitPopups', true) then
                ui.showMessage(data.text)
            end
        end,
    }
}
