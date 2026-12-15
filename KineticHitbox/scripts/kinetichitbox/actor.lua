local self = require('openmw.self')
local types = require('openmw.types')
local core = require('openmw.core')
local interfaces = require('openmw.interfaces')

local Actor, Weapon = types.Actor, types.Weapon
local Combat = interfaces.Combat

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

Combat.addOnHitHandler(function(attack)
    if not attack or not attack.successful then return end
    if not attack.attacker or not attack.attacker:isValid() then return end
    if not types.Player.objectIsInstance(attack.attacker) then return end
    if attack.sourceType ~= Combat.ATTACK_SOURCE_TYPES.Melee then return end

    local dmg = (attack.damage and attack.damage.health) or 0
    if dmg <= 0 then return end

    local weapon = Actor.getEquipment(attack.attacker, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not isTwoHandedCleaveWeapon(weapon) then
        return
    end

    attack.attacker:sendEvent('KineticHitbox_EvaluateHit', {
        target = self,
        baseDamage = dmg,
    })
end)

local function onResolveZone(data)
    if not data or not data.attacker or not data.attacker:isValid() then return end
    if Actor.isDead(self) then return end

    local isHumanoid = types.NPC.objectIsInstance(self)
    local zone = data.zone or 'Chest'
    local baseDmg = data.baseDamage or 0
    local skill = math.min(100, math.max(1, data.skill or 50))
    local skillRatio = (data.skillScaling ~= false) and (skill / 100.0) or 1.0
    local duration = data.traumaDuration or 8
    local health = Actor.stats.dynamic.health(self)
    local msg = nil

    if zone == 'Head' then
        local helmet = isHumanoid and Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.Helmet) or nil
        local hasHelmet = helmet and helmet:isValid()
        local rawGlance = hasHelmet and math.max(5, math.floor(65 - (skillRatio * 60))) or 0
        local isBlunt = (data.weaponType == Weapon.TYPE.BluntTwoClose or data.weaponType == Weapon.TYPE.BluntTwoWide)
        local glanceChance = isBlunt and math.max(5, math.floor(rawGlance * 0.65)) or rawGlance

        if hasHelmet and math.random(1, 100) <= glanceChance then
            pcall(function() core.sound.playSound3d('Heavy Armor Hit', self, { volume = 0.9, pitch = 1.32 }) end)
            if data.attacker and data.attacker:isValid() then
                data.attacker:sendEvent('KineticHitbox_Feedback', { glanced = true })
            end
        else
            local mult = 1.0 + ((data.headshotMult or 1.50) - 1.0) * (0.4 + (0.6 * skillRatio))
            local bonusDmg = math.max(0, math.floor(baseDmg * (mult - 1.0)))
            if bonusDmg > 0 and health and health.current > 1 then
                health.current = math.max(1, health.current - bonusDmg)
            end

            local effectiveConcussionChance = math.floor((data.concussionChance or 10) * (0.25 + (0.75 * skillRatio)))
            if math.random(1, 100) <= effectiveConcussionChance then
                msg = 'Headshot! Concussion!'
                core.sendGlobalEvent('KineticHitbox_RequestTrauma', {
                    target = self,
                    kind = 'concussion',
                    magnitude = math.max(10, math.floor((data.concussionMag or 35) * (0.5 + (0.5 * skillRatio)))),
                    duration = duration,
                })
            else
                msg = 'Headshot!'
            end
        end

    elseif zone == 'Arm' then
        local heldWeapon = isHumanoid and Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight) or nil
        if heldWeapon and heldWeapon:isValid() and Weapon.objectIsInstance(heldWeapon) then
            local effectiveDisarm = math.floor((data.disarmChance or 15) * (0.25 + (0.75 * skillRatio)))
            if math.random(1, 100) <= effectiveDisarm then
                msg = 'Weapon-Arm Hit! Disarmed!'
                local eq = Actor.getEquipment(self)
                if eq then
                    eq[Actor.EQUIPMENT_SLOT.CarriedRight] = nil
                    Actor.setEquipment(self, eq)
                end
                core.sendGlobalEvent('KineticHitbox_DisarmDrop', {
                    actor = self,
                    weapon = heldWeapon,
                })
            else
                msg = 'Hit Weapon Arm!'
            end
        else
            msg = 'Hit Arm!'
        end

    elseif zone == 'Legs' then
        local effectiveCrippleChance = math.floor((data.legCrippleChance or 50) * (0.25 + (0.75 * skillRatio)))
        if math.random(1, 100) <= effectiveCrippleChance then
            local effectiveBurden = math.max(25, math.floor((data.legBurden or 150) * (0.4 + (0.6 * skillRatio))))
            msg = 'Leg Hit! Crippled!'
            core.sendGlobalEvent('KineticHitbox_RequestTrauma', {
                target = self,
                kind = 'burden',
                magnitude = effectiveBurden,
                duration = duration,
            })
        else
            msg = 'Hit Legs!'
        end

    else
        msg = 'Chest Hit!'
    end

    if msg and data.showPopups then
        data.attacker:sendEvent('KineticHitbox_Feedback', { text = msg })
    end
end

return {
    eventHandlers = {
        KineticHitbox_ResolveZone = onResolveZone,
        KineticHitbox_ApplyTraumaSpell = function(data)
            if data and data.spellId then
                local active = Actor.activeSpells(self)
                pcall(function() active:remove(data.spellId) end)
                active:add({ id = data.spellId, effects = { 0 } })
            end
        end,
    }
}
