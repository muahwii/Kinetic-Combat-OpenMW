local self = require('openmw.self')
local types = require('openmw.types')
local interfaces = require('openmw.interfaces')

local Actor, Armor = types.Actor, types.Armor
local Combat = interfaces.Combat

local Weapon = types.Weapon
local nearby = require('openmw.nearby')
local core = require('openmw.core')
local util = require('openmw.util')

local pm_lastNpcCleaveTime = -100
local pm_npcDaggerTimes = {}
local PM_NPC_CLEAVE_COOLDOWN   = 2.0
local PM_NPC_CLEAVE_DECAY      = 0.50
local PM_NPC_CLEAVE_RANGE_2H   = 185
local PM_NPC_CLEAVE_RANGE_1H   = 125
local PM_NPC_MAX_TOTAL_TARGETS = 2
local PM_DAGGER_MIN_HOLD       = 0.40

local DAGGER_KEYWORDS = { "dagger", "dirk", "stiletto", "knife", "shank", "tanto" }

local function pm_isDaggerWeapon(weapon)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return false end
    local rec = Weapon.record(weapon)
    if not rec or rec.type ~= Weapon.TYPE.ShortBladeOneHand then return false end
    local idLower = string.lower((rec.id or "") .. " " .. (rec.name or ""))
    for _, kw in ipairs(DAGGER_KEYWORDS) do
        if string.find(idLower, kw, 1, true) ~= nil then return true end
    end
    return false
end

local function pm_hasAnyBodyArmor()
    for _, slot in pairs(Actor.EQUIPMENT_SLOT) do
        if slot ~= Actor.EQUIPMENT_SLOT.CarriedLeft then
            local ok, item = pcall(function() return Actor.getEquipment(self, slot) end)
            if ok and item and item:isValid() and Armor.objectIsInstance(item) then
                return true
            end
        end
    end
    return false
end

local hasShield

local function pm_getSymmetricalWeaponProfile(weapon, attacker)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return 1.0, 0, 0.0
    end
    local rec = Weapon.record(weapon)
    if not rec then return 1.0, 0, 0.0 end
    local wt = rec.type
    local idLower = string.lower((rec.id or "") .. " " .. (rec.name or ""))
    local isStaff  = (wt == Weapon.TYPE.BluntTwoWide) or (string.find(idLower, "staff", 1, true) ~= nil)
    local isDagger = pm_isDaggerWeapon(weapon)

    if wt == Weapon.TYPE.SpearTwoWide then
        local pen = 0.25
        if hasShield() then pen = pen + 0.15 elseif not pm_hasAnyBodyArmor() then pen = pen + 0.20 end
        return 1.15, 0, pen
    elseif isDagger then
        if types.Player.objectIsInstance(attacker) then
            local pen = 0.25
if hasShield() then pen = pen + 0.15 elseif not pm_hasAnyBodyArmor() then pen = pen + 0.20 end
return 1.15, 0, pen
else
local now = core.getSimulationTime()
local lastT = pm_npcDaggerTimes[attacker.id]
pm_npcDaggerTimes[attacker.id] = now
if lastT and (now - lastT) >= PM_DAGGER_MIN_HOLD then
local pen = 0.25
if hasShield() then pen = pen + 0.15 elseif not pm_hasAnyBodyArmor() then pen = pen + 0.20 end
return 1.15, 0, pen
end
end
return 1.0, 0, 0.0
elseif isStaff then
return 1.0, 8, 0.0
elseif wt == Weapon.TYPE.BluntOneHand then
for _, slot in pairs(Actor.EQUIPMENT_SLOT) do
local ok, item = pcall(function() return Actor.getEquipment(self, slot) end)
if ok and item and item:isValid() and Armor.objectIsInstance(item) then
local cond = types.Item.itemData(item).condition
if cond and cond > 0 then
types.Item.itemData(item).condition = math.max(0, math.floor(cond * 0.85))
end
end
end
return 1.0, 4, 0.0
end
return 1.0, 0, 0.0
end
local function pm_tryNpcSecondaryCleaveToPlayer(attacker, weapon, baseDamage)
if not attacker or not types.NPC.objectIsInstance(attacker) then return end
if types.Player.objectIsInstance(attacker) then return end
local now = core.getSimulationTime()
if (now - pm_lastNpcCleaveTime) < PM_NPC_CLEAVE_COOLDOWN then return end
if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then return end
if pm_isDaggerWeapon(weapon) then return end
local rec = Weapon.record(weapon)
local wt = rec.type
local idLower = string.lower((rec.id or "") .. " " .. (rec.name or ""))
local isStaff = (wt == Weapon.TYPE.BluntTwoWide) or (string.find(idLower, "staff", 1, true) ~= nil)
local isTwoHandOrSpear = (wt == Weapon.TYPE.LongBladeTwoHand or wt == Weapon.TYPE.BluntTwoClose or isStaff or wt == Weapon.TYPE.AxeTwoHand or wt == Weapon.TYPE.SpearTwoWide)
local isOneHandMelee = (not isTwoHandOrSpear and (wt == Weapon.TYPE.ShortBladeOneHand or wt == Weapon.TYPE.LongBladeOneHand or wt == Weapon.TYPE.BluntOneHand or wt == Weapon.TYPE.AxeOneHand))
if not isTwoHandOrSpear and not isOneHandMelee then return end
local maxRange = isOneHandMelee and PM_NPC_CLEAVE_RANGE_1H or PM_NPC_CLEAVE_RANGE_2H
local secondaryHits = 0
local maxSecondary = PM_NPC_MAX_TOTAL_TARGETS - 1
for _, actor in ipairs(nearby.actors) do
if secondaryHits >= maxSecondary then break end
if types.Player.objectIsInstance(actor) and actor.id ~= self.id and actor.id ~= attacker.id then
local dx = actor.position.x - attacker.position.x
local dy = actor.position.y - attacker.position.y
local dist = math.sqrt(dx * dx + dy * dy)
if dist <= maxRange then
pm_lastNpcCleaveTime = now
secondaryHits = secondaryHits + 1
actor:sendEvent('WeaponCleave_NpcSecondaryHit', {
attacker = attacker,
damage = math.max(1, math.floor((baseDamage or 0) * PM_NPC_CLEAVE_DECAY)),
})
end
end
end
end
local BASE_REACH = 128
local pendingCleaveArmorPen = 0.0
local pendingCleaveFatigue = 0

local function estimateActorArmorRating()
    local total = 0
    for _, slot in pairs(Actor.EQUIPMENT_SLOT) do
        local ok, item = pcall(function() return Actor.getEquipment(self, slot) end)
        if ok and item and item:isValid() and Armor.objectIsInstance(item) then
            local rec = Armor.record(item)
            if rec and rec.baseArmor then
                total = total + (rec.baseArmor * 0.35)
            end
        end
    end
    return total
end

local function getAttackerPenPowerMult(attacker, wt)
    local okStr, strStat = pcall(function() return Actor.stats.attributes.strength(attacker) end)
    local strVal = (okStr and strStat and strStat.modified) or 50
    local strMult = math.min(1.75, math.max(0.50, 0.50 + (strVal / 100.0)))

    local skillVal = 50
    if wt == Weapon.TYPE.AxeTwoHand then
        local okSk, sk = pcall(function() return types.NPC.stats.skills.axe(attacker) end)
        skillVal = (okSk and sk and sk.modified) or 50
    elseif wt == Weapon.TYPE.BluntTwoClose then
        local okSk, sk = pcall(function() return types.NPC.stats.skills.bluntweapon(attacker) end)
        skillVal = (okSk and sk and sk.modified) or 50
    end
    local skillMult = math.min(1.60, math.max(0.50, 0.50 + (skillVal / 100.0)))

    return strMult * skillMult
end

local function pm_getAttackerFatigueForm(attacker)
    local okF, fat = pcall(function() return Actor.stats.dynamic.fatigue(attacker) end)
    if not okF or not fat or not fat.base or fat.base <= 0 then return 1.0 end
    local ratio = (fat.current or 0) / fat.base
    if ratio >= 0.25 then return 1.0 end
    return math.max(0.0, ratio / 0.25)
end
local function getPrimarySweetSpotProfile(weapon, attacker)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return 1.0, 0, 0.0
    end
    local rec = Weapon.record(weapon)

if not rec then return 1.0, 0, 0.0 end
local maxRange = (BASE_REACH * (rec.reach or 1.0)) + 30
local dx = self.position.x - attacker.position.x
local dy = self.position.y - attacker.position.y
local dist = math.sqrt(dx * dx + dy * dy)
local form = pm_getAttackerFatigueForm(attacker)
local ratio = dist / math.max(1, maxRange)
local wt = rec.type
if wt == Weapon.TYPE.SpearTwoWide then
if ratio >= 0.68 then
return 1.0 + (0.25 * form), math.floor(10 * form + 0.5), 0.0
elseif ratio < 0.35 then
return 0.80, 0, 0.0
end
elseif wt == Weapon.TYPE.BluntTwoWide then
if ratio >= 0.55 and ratio <= 0.95 then
return 1.08, 16, 0.0
end
elseif wt == Weapon.TYPE.BluntTwoClose then
if ratio >= 0.60 and ratio <= 0.95 then
local pen = math.min(0.85, 0.35 * getAttackerPenPowerMult(attacker, wt))
return 1.0 + (0.25 * form), math.floor(14 * form + 0.5), pen * form
end
elseif wt == Weapon.TYPE.AxeTwoHand then
if ratio >= 0.60 and ratio <= 0.95 then
local pen = math.min(0.85, 0.30 * getAttackerPenPowerMult(attacker, wt))
return 1.0 + (0.20 * form), 0, pen * form
end
elseif wt == Weapon.TYPE.LongBladeTwoHand then
if ratio >= 0.45 and ratio <= 0.95 then
return 1.0 + (0.15 * form), 0, 0.0
end
end
return 1.0, 0, 0.0
end
local isProcessingCleave = false

hasShield = function()
    if not types.NPC.objectIsInstance(self) and not types.Creature.objectIsInstance(self) then
        return false
    end
    local ok, shield = pcall(function()
        return Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedLeft)
    end)
    return ok and shield and shield:isValid() and Armor.objectIsInstance(shield)
end

local pm_lastShieldBlockTime = -100
local function pm_isNGardeActive()
    return (interfaces and (interfaces.NGarde ~= nil or interfaces.ngarde ~= nil))
        or (core.contentFiles and (core.contentFiles.has("ngarde.omwscripts") or core.contentFiles.has("NGarde.omwscripts") or core.contentFiles.has("ngarde.esp") or core.contentFiles.has("NGarde.esp")))
end

local function pm_wasShieldPhysicallyHit(attack)
    if not attack or not attack.attacker or not attack.attacker:isValid() then
        return false
    end
    local yaw = self.rotation:getYaw()
    local leftX = -math.cos(yaw)
    local leftY = math.sin(yaw)
    local bbox = self:getBoundingBox()
    local s = math.max(0.1, self.scale or 1)
    local halfWidth = (bbox and bbox.halfSize) and math.max(4.0, math.max(bbox.halfSize.x, bbox.halfSize.y)) or (18.0 * s)
    local height = (bbox and bbox.halfSize and bbox.halfSize.z > 0) and (bbox.halfSize.z * 2.0) or (124.0 * s)

    if attack.hitPos then
        local offset = attack.hitPos - self.position
        local zRatio = offset.z / math.max(1.0, height)
        if zRatio < 0.36 or zRatio > 0.83 then
            return false
        end
        local leftDot = (offset.x * leftX + offset.y * leftY)
        return leftDot >= (halfWidth * 0.35)
    end

    local atkOffset = attack.attacker.position - self.position
    local dist = math.sqrt(atkOffset.x * atkOffset.x + atkOffset.y * atkOffset.y)
    if dist <= 0 then return false end
    local atkLeftDot = (atkOffset.x * leftX + atkOffset.y * leftY) / dist
    return atkLeftDot >= 0.25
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
    if attack.isWeaponCleave then return end
    if not attack.attacker or not attack.attacker:isValid() then return end
    local isPlayerAttacker = types.Player.objectIsInstance(attack.attacker)
    local isNpcAttacker = types.NPC.objectIsInstance(attack.attacker)
    if not isPlayerAttacker and not isNpcAttacker then return end
    if attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Magic
       or attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Ranged then
        return
    end

    local remainingDmg = (attack.damage and attack.damage.health) or 0; if remainingDmg <= 0 and attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) and Weapon.record(attack.weapon).type == Weapon.TYPE.BluntOneHand then remainingDmg = 3 end
    if pm_isNGardeActive() then
        if remainingDmg <= 0 then return end
    end
    local shieldHit = (not pm_isNGardeActive()) and (remainingDmg <= 0)
        and hasShield()
        and (Actor.getStance(self) == Actor.STANCE.Weapon)
        and isFacingAttacker(attack.attacker)
        and pm_wasShieldPhysicallyHit(attack)
    local blocked = false
    if shieldHit then
        local nowBlk = core.getSimulationTime()
        local wRec = (attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon)) and Weapon.record(attack.weapon) or nil
        local wtBlk = wRec and wRec.type or nil
        local isTwoHandBlk = (wtBlk == Weapon.TYPE.LongBladeTwoHand or wtBlk == Weapon.TYPE.BluntTwoClose or wtBlk == Weapon.TYPE.BluntTwoWide or wtBlk == Weapon.TYPE.AxeTwoHand or wtBlk == Weapon.TYPE.SpearTwoWide)
        local holdChance = isTwoHandBlk and 0.30 or 0.45
        if (nowBlk - pm_lastShieldBlockTime) >= 2.5 and math.random() <= holdChance then
            pm_lastShieldBlockTime = nowBlk
            blocked = true
        else
            local baseChip = (wRec and (wRec.slashMaxDamage or wRec.chopMaxDamage or wRec.thrustMaxDamage)) or 12
            local chipMult = isTwoHandBlk and 0.45 or 0.35
            remainingDmg = math.max(isTwoHandBlk and 6 or 3, math.floor(baseChip * chipMult))
        end
    elseif remainingDmg <= 0 and hasShield() then
        local wRec = (attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon)) and Weapon.record(attack.weapon) or nil
        local baseChip = (wRec and (wRec.slashMaxDamage or wRec.chopMaxDamage or wRec.thrustMaxDamage)) or 12
        remainingDmg = math.max(4, math.floor(baseChip * 0.55))
    end

    if isProcessingCleave then
        if blocked then
            attack.attacker:sendEvent('WeaponCleave_ShieldBlocked', {})
            return
        end
        if pendingCleaveArmorPen > 0 and remainingDmg > 0 then
            local ar = estimateActorArmorRating()
            local bonusPen = math.max(1, math.floor((ar * pendingCleaveArmorPen * 0.65) + (remainingDmg * pendingCleaveArmorPen * 0.35) + 0.5))
            attack.damage.health = remainingDmg + bonusPen
        end
        if pendingCleaveFatigue > 0 then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + pendingCleaveFatigue
        end
        return
    end

    if blocked then
        attack.attacker:sendEvent('WeaponCleave_ShieldBlocked', {})
        return
    end

    if remainingDmg > 0 then
        local sweetMult, fatigueBonus, armorPen = getPrimarySweetSpotProfile(attack.weapon, attack.attacker); local symMult, symFatigue, symPen = pm_getSymmetricalWeaponProfile(attack.weapon, attack.attacker); if true then sweetMult = sweetMult * symMult; fatigueBonus = fatigueBonus + symFatigue; armorPen = math.max(armorPen, symPen) end
        if sweetMult ~= 1.0 then
            remainingDmg = math.max(1, math.floor(remainingDmg * sweetMult + 0.5))
        end
        local targetAr = estimateActorArmorRating()
        if armorPen > 0 then
            local bonusPen = math.max(1, math.floor((targetAr * armorPen * 0.65) + (remainingDmg * armorPen * 0.35) + 0.5))
            remainingDmg = remainingDmg + bonusPen
        end
        attack.damage.health = remainingDmg
        if fatigueBonus > 0 then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + fatigueBonus
        end
        local is1H = attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) and (Weapon.record(attack.weapon).type == Weapon.TYPE.ShortBladeOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.LongBladeOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.BluntOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.AxeOneHand); local heavyArmorStopped = (not is1H) and (targetAr >= 35) and (remainingDmg < (targetAr * 0.65))
        if not heavyArmorStopped then
            if isNpcAttacker then pm_tryNpcSecondaryCleaveToPlayer(attack.attacker, attack.weapon, remainingDmg) else attack.attacker:sendEvent('WeaponCleave_Trigger', { primaryTargetId = self.id, rawDamage = remainingDmg }) end
        end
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
    if safeWeapon and string.find(tostring(safeWeapon.recordId or ""), "^Generated:") ~= nil then
        safeWeapon = nil
    end

    isProcessingCleave = true
    pendingCleaveArmorPen = data.armorPen or 0.0
    pendingCleaveFatigue = data.fatigueDamage or 0
    local okHit = pcall(function()
        Combat.onHit({
            attacker = data.attacker,
            weapon = safeWeapon,
            sourceType = Combat.ATTACK_SOURCE_TYPES.Melee,
            isWeaponCleave = true,
            strength = 1.0,
            successful = true,
            damage = {
                health = appliedDmg,
                fatigue = pendingCleaveFatigue,
            },
        })
    end)
    if not okHit then
        health.current = math.max(0, health.current - appliedDmg)
        if pendingCleaveFatigue > 0 then
            local fat = Actor.stats.dynamic.fatigue(self)
            if fat then
                fat.current = math.max(0, fat.current - pendingCleaveFatigue)
            end
        end
    end
    pendingCleaveArmorPen = 0.0
    pendingCleaveFatigue = 0
    isProcessingCleave = false

    if enforceNonLethal and health.current < 1 and health.current > 0 then
        health.current = 1
    end

    local maxHp = math.max(1, (health and health.base) or 1)
    local hpRatio = (health and health.current or 0) / maxHp
    local allowAggroLock = (data.isFirstTarget ~= false) and (hpRatio > 0.20)
    if allowAggroLock and not Actor.isDead(self) and data.attacker and data.attacker:isValid() then
        pcall(function()
            local aiIface = require('openmw.interfaces').AI
            if aiIface and aiIface.startPackage then
                aiIface.startPackage({
                    type = 'Combat',
                    target = data.attacker,
                })
            end
        end)
    end
end

local function onParried(data)
    if Actor.isDead(self) then return end
    local drain = (data and data.fatigueDrain) or 22
    local fatigue = Actor.stats.dynamic.fatigue(self)
    if fatigue then
        fatigue.current = math.max(0, fatigue.current - drain)
    end
end

return {
    eventHandlers = {
        WeaponCleave_TakeHit = onTakeCleaveHit,
        WeaponCleave_Parried = onParried,
    }
}
