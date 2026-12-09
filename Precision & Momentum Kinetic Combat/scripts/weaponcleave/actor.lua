local self = require('openmw.self')
local types = require('openmw.types')
local interfaces = require('openmw.interfaces')

local Actor, Armor = types.Actor, types.Armor
local Combat = interfaces.Combat

local isProcessingCleave = false

local function hasShield()
    if not types.NPC.objectIsInstance(self) then
        return false
    end
    local ok, shield = pcall(function()
        return Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedLeft)
    end)
    return ok and shield and shield:isValid() and Armor.objectIsInstance(shield)
end

local function isFacingAttacker(attacker)
    local dx = attacker.position.x - self.position.x
    local dy = attacker.position.y - self.position.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= 0 then return true end
    local yaw = self.rotation:getYaw()
    return ((math.sin(yaw) * (dx / dist)) + (math.cos(yaw) * (dy / dist))) >= 0.2
end

Combat.addOnHitHandler(function(attack)
    if not attack or not attack.successful then return end
    if not attack.attacker or not attack.attacker:isValid() then return end
    if not types.Player.objectIsInstance(attack.attacker) then return end
    if attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Magic
       or attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Ranged then
        return
    end

    local remainingDmg = (attack.damage and attack.damage.health) or 0
    local blocked = (remainingDmg <= 0)
        and hasShield()
        and (Actor.getStance(self) == Actor.STANCE.Weapon)
        and isFacingAttacker(attack.attacker)

    if isProcessingCleave then
        if blocked then
            attack.attacker:sendEvent('WeaponCleave_ShieldBlocked', {})
        end
        return
    end

    if blocked then
        attack.attacker:sendEvent('WeaponCleave_ShieldBlocked', {})
        return
    end

    if remainingDmg > 0 then
        attack.attacker:sendEvent('WeaponCleave_Trigger', {
            primaryTargetId = self.id,
            rawDamage = remainingDmg,
        })
    end
end)

local function onTakeCleaveHit(data)
    if not data or not data.attacker or not data.attacker:isValid() then return end
    if data.attacker.id == self.id then return end
    if Actor.isDead(self) then return end

    local health = Actor.stats.dynamic.health(self)
    local currentHp = health and health.current or 0
    if currentHp <= 0 then return end

    local enforceNonLethal = (data.nonLethal ~= false) and (not data.isFirstTarget)
    local appliedDmg = data.damage or 0

    if enforceNonLethal then
        local maxNonLethalDmg = math.max(0, math.floor(currentHp - 1))
        if maxNonLethalDmg <= 0 then
            return
        end
        appliedDmg = math.min(appliedDmg, maxNonLethalDmg)
    end

    local safeWeapon = (data.weapon and data.weapon:isValid()) and data.weapon or nil

    isProcessingCleave = true
    Combat.onHit({
        attacker = data.attacker,
        weapon = safeWeapon,
        sourceType = Combat.ATTACK_SOURCE_TYPES.Melee,
        strength = 1.0,
        successful = true,
        damage = {
            health = appliedDmg,
        },
    })
    isProcessingCleave = false

    if enforceNonLethal and health.current < 1 and health.current > 0 then
        health.current = 1
    end
end

return {
    eventHandlers = {
        WeaponCleave_TakeHit = onTakeCleaveHit,
    }
}
