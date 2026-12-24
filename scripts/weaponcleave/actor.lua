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
pcall(function()
    local iData = types.Item.itemData(item)
    if iData and iData.condition and iData.condition > 0 then
        iData.condition = math.max(0, math.floor(iData.condition * 0.85))
    end
end)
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
    if not attacker or not attacker:isValid() then
        return 1.0, 0, 0.0
    end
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
local animation = require('openmw.animation')
local function safeAnimPlaying(group)
    local ok, res = pcall(animation.isPlaying, self, group)
    return ok and res
end
local betaFlags = { enableShieldRimSkim = true, enableMomentumPoise = true, enableSpellKnockback = true, enableHitSparks = true, enableHitstop = true }
local function pm_isLong2HType(wt) return wt == Weapon.TYPE.LongBladeTwoHand or wt == Weapon.TYPE.AxeTwoHand or wt == Weapon.TYPE.BluntTwoWide or wt == Weapon.TYPE.BluntTwoClose or wt == Weapon.TYPE.SpearTwoWide end

local pm_poiseMax = 65
local pm_poiseCur = 65
local pm_lastPoiseHitTime = 0

local function pm_fx(pos, fxType, hitstop)
    core.sendGlobalEvent('PM_KineticFX', { pos = pos, fxType = fxType, sparks = (betaFlags.enableHitSparks ~= false), hitstop = (hitstop == true) and (betaFlags.enableHitstop ~= false) })
end

local function pm_pushActorAway(fromActor, dist)
    if not fromActor or not types.Player.objectIsInstance(fromActor) or not fromActor:isValid() or Actor.isDead(self) then return end
    local dx = self.position.x - fromActor.position.x
    local dy = self.position.y - fromActor.position.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len <= 0.01 then return end
    local dir = util.vector3(dx / len, dy / len, 0)
    local step = math.min(48, math.max(12, dist or 36))
    local startPos = self.position + util.vector3(0, 0, 28)
    local endPos = startPos + (dir * (step + 18))
    local okRay, ray = pcall(nearby.castRay, startPos, endPos, { ignore = self })
    local safeDist = step
    if okRay and ray and ray.hit and ray.hitPos then
        local hitDist = (ray.hitPos - startPos):length()
        safeDist = math.max(0, hitDist - 22)
    end
    if safeDist >= 6 and self.teleport then
        core.sendGlobalEvent('PM_PushActor', { actor = self.object, pos = self.position + (dir * safeDist) })
    end
    -- Environmental Wall-Pin & Corner Crushing when knocked into a wall/pillar
    if (betaFlags.enableHandleStrikes ~= false) and okRay and ray and ray.hit and step >= 22 and safeDist < (step * 0.65) then
        local hp = Actor.stats.dynamic.health(self)
        local fat = Actor.stats.dynamic.fatigue(self)
        local crunchDmg = math.max(5, math.floor((step - safeDist) * 0.35))
        if hp and hp.current > crunchDmg then
            hp.current = math.max(1, hp.current - crunchDmg)
        end
        if fat then
            fat.current = math.max(0, fat.current - 18)
        end
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        pm_fx(self.position + util.vector3(0, 0, 88), 'poise_break', true)
    end
end

local function pm_broadcastAllyShock(shockPos)
    local sx, sy, sz = shockPos.x, shockPos.y, shockPos.z
    for _, act in ipairs(nearby.actors) do
        if act.id ~= self.id and act:isValid() and not Actor.isDead(act) then
            local ap = act.position
            local dx, dy, dz = ap.x - sx, ap.y - sy, ap.z - sz
            if math.abs(dx) <= 265 and math.abs(dy) <= 265 and math.abs(dz) <= 265 and ((dx * dx + dy * dy + dz * dz) <= 67600) then
                act:sendEvent('PM_AllyShock', { pos = shockPos })
            end
        end
    end
end

local function pm_applyPoiseDamage(amount, attacker, impactPos)
    local now = core.getSimulationTime()
    local ar = estimateActorArmorRating()
    local okStr, strStat = pcall(function() return Actor.stats.attributes.strength(self) end)
    local str = (okStr and strStat and strStat.modified) or 45
    local fat = Actor.stats.dynamic.fatigue(self)
    local fatRatio = (fat and fat.base and fat.base > 0) and math.max(0.15, math.min(1.0, fat.current / fat.base)) or 1.0

    -- Heavy armor boosts max poise, while exhausted stamina lowers effective poise & slows recovery
    local massBonus = 0
    if types.Creature.objectIsInstance(self) then
        local lvlStat = Actor.stats and Actor.stats.level and Actor.stats.level(self)
        local cLvl = (lvlStat and lvlStat.current) or 1
        massBonus = math.min(45, cLvl * 1.4)
    end
    pm_poiseMax = math.max(28, (35 + (ar * 0.75) + (str * 0.35) + massBonus) * (0.65 + 0.35 * fatRatio))
    local recoveryWindow = (ar >= 45) and 5.2 or ((ar >= 20) and 3.8 or 2.6)
    if (now - pm_lastPoiseHitTime) > recoveryWindow then
        pm_poiseCur = pm_poiseMax
    end
    pm_lastPoiseHitTime = now

    local effAmount = (amount or 15) * ((fatRatio < 0.30) and 1.35 or 1.0)
    pm_poiseCur = math.max(0, pm_poiseCur - effAmount)
    if pm_poiseCur <= 0 then
        pm_poiseCur = pm_poiseMax * ((fatRatio < 0.30) and 0.45 or 0.65)
        if not fat or (fat.current or 0) > 0 then
            pm_fx(impactPos or (self.position + util.vector3(0, 0, 92)), 'poise_break', true)
        end
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        if fat then fat.current = math.max(0, fat.current - ((fatRatio < 0.30) and 28 or 20)) end
        if attacker then pm_pushActorAway(attacker, (ar >= 45) and 18 or 28) end
        pm_broadcastAllyShock(impactPos or self.position)
        return true
    end
    return false
end

local function pm_checkWindUpInterrupt(attacker, dmgVal, impactPos)
    if Actor.isDead(self) then return end
    local isWindingUp = (self.controls and (self.controls.use or 0) > 0)
        or safeAnimPlaying('weapononehand')
        or safeAnimPlaying('weapontwohand')
        or safeAnimPlaying('weapontwowide')
    if isWindingUp and (dmgVal or 0) >= 8 then
        if self.controls then self.controls.use = 0 end
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        local fat = Actor.stats.dynamic.fatigue(self)
        if fat then fat.current = math.max(0, fat.current - 16) end
        pm_applyPoiseDamage(18, attacker, impactPos)
    end
end

local function pm_checkSpellCastInterrupt(attacker, forceDmg)
    if Actor.isDead(self) or (betaFlags.enableSmartAI == false) then return end
    local isCasting = (Actor.getStance(self) == Actor.STANCE.Spell)
        or safeAnimPlaying('spellcast')
        or safeAnimPlaying('spellself')
        or safeAnimPlaying('spelltarget')
        or safeAnimPlaying('spelltouch')
    if not isCasting then return end
    local will = (Actor.stats and Actor.stats.attributes and Actor.stats.attributes.willpower(self).modified) or 40
    local threshold = 10 + (will * 0.18)
    if (forceDmg or 0) >= threshold then
        pcall(animation.cancel, self, 'spellcast')
        pcall(animation.cancel, self, 'spelltarget')
        pcall(animation.cancel, self, 'spelltouch')
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        pm_pushActorAway(attacker, 38)
        pm_fx(self.position + util.vector3(0, 0, 96), 'spell_interrupt', true)
        local fat = Actor.stats.dynamic.fatigue(self)
        if fat then fat.current = math.max(0, fat.current - 22) end
    else
        pm_pushActorAway(attacker, 14)
    end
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
    if betaFlags.masterModEnabled == false then return end
    if not attack or not attack.successful then return end
    if attack.isWeaponCleave and not isProcessingCleave then return end
    if not attack.attacker or not attack.attacker:isValid() then return end
    local isPlayerAttacker = types.Player.objectIsInstance(attack.attacker)
    local isNpcAttacker = types.NPC.objectIsInstance(attack.attacker)
    if isPlayerAttacker and not isProcessingCleave and attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) then
        local wtChk = Weapon.record(attack.weapon).type
        if wtChk ~= Weapon.TYPE.MarksmanBow and wtChk ~= Weapon.TYPE.MarksmanCrossbow and wtChk ~= Weapon.TYPE.MarksmanThrown then
            attack.successful = false
            if attack.damage then attack.damage.health = 0; attack.damage.fatigue = 0 end
            return
        end
    end
    if not isPlayerAttacker and not isNpcAttacker then return end
    if attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Magic
       or attack.sourceType == Combat.ATTACK_SOURCE_TYPES.Ranged then
        return
    end

    local remainingDmg = (attack.damage and attack.damage.health) or 0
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
        local dxS = attack.attacker.position.x - self.position.x
        local dyS = attack.attacker.position.y - self.position.y
        local dS = math.max(0.01, math.sqrt(dxS * dxS + dyS * dyS))
        local yawS = self.rotation:getYaw()
        local faceDot = (math.sin(yawS) * (dxS / dS)) + (math.cos(yawS) * (dyS / dS))
        local atkPitch = (attack.attacker and attack.attacker.rotation) and attack.attacker.rotation:getPitch() or 0
        local zDeltaBlk = ((attack.attacker.position.z or 0) - (self.position.z or 0))
        local isJumpHeadshot = (zDeltaBlk >= 16) or (atkPitch < -0.24)
        local isOverheadTopRim = (attack.type == (Combat and Combat.ATTACK_TYPE and Combat.ATTACK_TYPE.Chop)) or (atkPitch < -0.15) or isJumpHeadshot
        local isLowLegSnipe = (atkPitch > 0.16) or (((self.position.z or 0) - (attack.attacker.position.z or 0)) >= 18)
        local isRimSkim = (faceDot >= 0.12 and faceDot <= 0.64) or isOverheadTopRim or isLowLegSnipe

        local wRec = (attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon)) and Weapon.record(attack.weapon) or nil
        local wtBlk = wRec and wRec.type or nil
        local isTwoHandBlk = pm_isLong2HType(wtBlk)
        local isBluntBlk = (wtBlk == Weapon.TYPE.BluntOneHand or wtBlk == Weapon.TYPE.BluntTwoClose or wtBlk == Weapon.TYPE.BluntTwoWide)
        local baseChip = (wRec and (wRec.slashMaxDamage or wRec.chopMaxDamage or wRec.thrustMaxDamage)) or 12

        if isJumpHeadshot and (betaFlags.enableShieldRimSkim ~= false) then
            -- Clean jump-slash / high-angle strike over the shield's top rim straight onto the head
            pm_fx(self.position + util.vector3(0, 0, 114), 'headshot', true)
            remainingDmg = math.max(5, math.floor(baseChip * 1.15))
            pm_applyPoiseDamage(24, attack.attacker, self.position + util.vector3(0, 0, 114))
        elseif isLowLegSnipe and (betaFlags.enableShieldRimSkim ~= false) then
            -- Clean slash or thrust at exposed legs beneath the bottom shield rim
            pm_fx(self.position + util.vector3(0, 0, 28), 'shield_skim', false)
            remainingDmg = math.max(3, math.floor(baseChip * 0.68))
            pm_applyPoiseDamage(18, attack.attacker, self.position + util.vector3(0, 0, 28))
        elseif isRimSkim and (betaFlags.enableShieldRimSkim ~= false) then
            -- Dark & Darker style top-rim overhead bypass / side rim skim: 50% base minus Block skill scaling
            local okBlk, blkStat = pcall(function() return types.NPC.stats.skills.block(self) end); local defBlock = (okBlk and blkStat and blkStat.modified) or 20
            local rimFrac = isOverheadTopRim and math.max(0.18, 0.52 - (defBlock * 0.003)) or 0.45
            pm_fx(self.position + util.vector3(0, 0, isOverheadTopRim and 106 or 88), 'shield_skim', false)
            remainingDmg = math.max(3, math.floor(baseChip * rimFrac))
            pm_applyPoiseDamage(isOverheadTopRim and 18 or 14, attack.attacker, self.position + util.vector3(0, 0, 96))
        else
            local fatBlk = Actor.stats.dynamic.fatigue(self)
            local fatRatio = (fatBlk and fatBlk.base > 0) and (fatBlk.current / fatBlk.base) or 1.0
            local baseHold = isTwoHandBlk and 0.24 or (isBluntBlk and 0.28 or 0.31)
            local holdChance = baseHold * math.max(0.25, fatRatio)
            if (nowBlk - pm_lastShieldBlockTime) >= 2.5 and math.random() <= holdChance then
                pm_lastShieldBlockTime = nowBlk
                blocked = true
                pm_fx(self.position + util.vector3(0, 0, 88), 'plate', false)
                if fatBlk then fatBlk.current = math.max(0, fatBlk.current - (isTwoHandBlk and 26 or (isBluntBlk and 18 or 14))) end
            else
                -- Guard-Crush: heavy or blunt blow breaks through block stability
                local chipMult = isTwoHandBlk and 0.52 or (isBluntBlk and 0.45 or 0.40)
                remainingDmg = math.max(isTwoHandBlk and 7 or 4, math.floor(baseChip * chipMult))
                pm_applyPoiseDamage(isTwoHandBlk and 26 or (isBluntBlk and 20 or 16), attack.attacker, self.position + util.vector3(0, 0, 88))
            end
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
    -- Dark & Darker Shield-on-Back Protection: slung shield (sheathed or 2H equipped) deflects rear-torso hits
    if remainingDmg > 0 and (betaFlags.enableShieldRimSkim ~= false) and hasShield() and not isFacingAttacker(attack.attacker) then
        local eqR = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
        local is2HEq = eqR and eqR:isValid() and Weapon.objectIsInstance(eqR) and (
            Weapon.record(eqR).type == Weapon.TYPE.LongBladeTwoHand or Weapon.record(eqR).type == Weapon.TYPE.AxeTwoHand
            or Weapon.record(eqR).type == Weapon.TYPE.BluntTwoWide or Weapon.record(eqR).type == Weapon.TYPE.BluntTwoClose
            or Weapon.record(eqR).type == Weapon.TYPE.SpearTwoWide)
        if (Actor.getStance(self) == Actor.STANCE.Nothing) or is2HEq then
            local shObj = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedLeft)
            local shAr = (shObj and shObj:isValid() and Armor.objectIsInstance(shObj)) and (Armor.record(shObj).baseArmor or 20) or 20
            local backMit = math.min(0.45, 0.22 + (shAr * 0.0025))
            remainingDmg = math.max(1, math.floor(remainingDmg * (1.0 - backMit) + 0.5))
            pm_fx(self.position + util.vector3(0, 0, 86), 'shield_skim', false)
        end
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

        local is1H = attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) and (Weapon.record(attack.weapon).type == Weapon.TYPE.ShortBladeOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.LongBladeOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.BluntOneHand or Weapon.record(attack.weapon).type == Weapon.TYPE.AxeOneHand); local heavyArmorStopped = (not is1H) and (targetAr >= 35) and (remainingDmg < (targetAr * 0.65))
                        if isNpcAttacker and attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) then
            local wtNpc = Weapon.record(attack.weapon).type
            local isNpcLong2H = pm_isLong2HType(wtNpc)
            if isNpcLong2H then
                local distAtk = (self.position - attack.attacker.position):length()
                if distAtk < 48.0 then
                    remainingDmg = math.max(1, math.floor(remainingDmg * 0.50 + 0.5))
                    fatigueBonus = fatigueBonus + 20
                    pm_fx(self.position + util.vector3(0, 0, 88), 'handle_thud', false)
                    pm_pushActorAway(attack.attacker, 38.0)
                    heavyArmorStopped = true
                elseif distAtk < 88.0 then
                    remainingDmg = math.max(1, math.floor(remainingDmg * 0.78 + 0.5))
                end
            end
        end
                if attack.weapon and attack.weapon:isValid() and Weapon.objectIsInstance(attack.weapon) then
            local wtDir = Weapon.record(attack.weapon).type
            if attack.type == (Combat and Combat.ATTACK_TYPE and Combat.ATTACK_TYPE.Thrust) and (wtDir == Weapon.TYPE.SpearTwoWide or wtDir == Weapon.TYPE.ShortBladeOneHand) then
                remainingDmg = math.max(1, math.floor(remainingDmg * 1.15 + 0.5))
            elseif attack.type == (Combat and Combat.ATTACK_TYPE and Combat.ATTACK_TYPE.Chop) and (wtDir == Weapon.TYPE.AxeOneHand or wtDir == Weapon.TYPE.AxeTwoHand
                or wtDir == Weapon.TYPE.BluntOneHand or wtDir == Weapon.TYPE.BluntTwoClose or wtDir == Weapon.TYPE.BluntTwoWide) then
                remainingDmg = math.max(1, math.floor(remainingDmg * 1.15 + 0.5))
                fatigueBonus = fatigueBonus + 12
            end
        end
        local dzElev = (attack.attacker.position.z or 0) - (self.position.z or 0)
        if (betaFlags.enableHandleStrikes ~= false) and dzElev >= 18.0 then
            remainingDmg = math.max(1, math.floor(remainingDmg * 1.12 + 0.5))
            fatigueBonus = fatigueBonus + 10
        elseif dzElev <= -22.0 then
            if attack.attacker and attack.attacker:isValid() then
                attack.attacker:sendEvent('WeaponCleave_Parried', { fatigueDrain = 5 })
            end
        end
        attack.damage.health = remainingDmg
        if fatigueBonus > 0 then
            attack.damage.fatigue = (attack.damage.fatigue or 0) + fatigueBonus
        end
        local hitPos3D = self.position + util.vector3(0, 0, 90)
        if targetAr >= 35 then
            pm_fx(hitPos3D, 'plate', false)
        end
        local poiseHit = (remainingDmg * 0.65) + (fatigueBonus * 0.85) + (armorPen * 35)
        pm_applyPoiseDamage(poiseHit, attack.attacker, hitPos3D)
        pm_checkSpellCastInterrupt(attack.attacker, remainingDmg + (fatigueBonus * 0.5))
        pm_checkWindUpInterrupt(attack.attacker, remainingDmg, hitPos3D)
        if Actor.isDead(self) then pm_broadcastAllyShock(hitPos3D) end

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

    local tFatChk = Actor.stats and Actor.stats.dynamic and Actor.stats.dynamic.fatigue(self)
    local isGrounded = (currentHp <= 1.5) or (tFatChk ~= nil and (tFatChk.current or 1) <= 0)
    local enforceNonLethal = (data.nonLethal ~= false) and (not data.isFirstTarget) and (not isGrounded)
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
    local atkPayload = {
        attacker = data.attacker,
        weapon = safeWeapon,
        sourceType = data.isProjectile and Combat.ATTACK_SOURCE_TYPES.Ranged or Combat.ATTACK_SOURCE_TYPES.Melee,
        hitPos = data.hitPos,
        isWeaponCleave = true,
        strength = 1.0,
        successful = true,
        damage = {
            health = appliedDmg,
            fatigue = pendingCleaveFatigue,
        },
    }
    pcall(function() Combat.onHit(atkPayload) end)
    local postEngineDmg = (atkPayload.damage and atkPayload.damage.health)
    if postEngineDmg ~= nil and postEngineDmg <= 0 and appliedDmg > 0 then
        -- Engine blocked damage (e.g. Resist Normal Weapons on Scamps/Ghosts with non-magical/non-silver weapons)
        pendingCleaveArmorPen = 0.0
        pendingCleaveFatigue = 0
        isProcessingCleave = false
        if types.Player.objectIsInstance(data.attacker) then
            data.attacker:sendEvent('BodyWeakpoints_Notify', { msg = 'Your weapon has no effect.' })
        end
        pcall(core.sound.playSound3d, 'Weapon Swish', self, { volume = 0.85, pitch = 1.25 })
        return
    end
    local finalDmg = math.max(1, math.floor((postEngineDmg or appliedDmg) + 0.5))
    local finalFat = math.max(0, math.floor(((atkPayload.damage and atkPayload.damage.fatigue) or pendingCleaveFatigue) + 0.5))
    if enforceNonLethal then
        finalDmg = math.min(finalDmg, math.max(0, math.floor(currentHp - 1)))
    end
    if (currentHp - health.current) < 1.0 and finalDmg > 0 then
        health.current = math.max(0, currentHp - finalDmg)
    end
    if finalFat > 0 then
        local fat = Actor.stats.dynamic.fatigue(self)
        if fat then
            fat.current = math.max(0, fat.current - finalFat)
        end
    end
    pendingCleaveArmorPen = 0.0
    pendingCleaveFatigue = 0
    isProcessingCleave = false

    if enforceNonLethal and health.current < 1 and health.current > 0 then
        health.current = 1
    end

    if finalDmg > 0 then
        local impactPos = data.hitPos or (self.position + util.vector3(0, 0, 88))
        pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
        if core.contentFiles and core.contentFiles.has('Impact Effects.omwscripts') then
            local rec = self.type and self.type.record and self.type.record(self) or nil
            local mdl = string.lower(tostring((rec and rec.model) or ''))
            local mat = 'Dmg'
            if string.find(mdl, 'skeleton', 1, true) or string.find(mdl, 'lich', 1, true) or string.find(mdl, 'bonelord', 1, true) then
                mat = 'DmgSkeleton'
            elseif string.find(mdl, 'centurion', 1, true) or string.find(mdl, 'dwrv', 1, true) or string.find(mdl, 'dwemer', 1, true) then
                mat = 'DmgDwemer'
            elseif string.find(mdl, 'atronach_frost', 1, true) then
                mat = 'DmgFrost'
            elseif string.find(mdl, 'atronach_fire', 1, true) or string.find(mdl, 'atronach_flame', 1, true) then
                mat = 'DmgFire'
            elseif string.find(mdl, 'dremora', 1, true) or string.find(mdl, 'ghost', 1, true) or string.find(mdl, 'wraith', 1, true) then
                mat = 'DmgGhost'
            end
            core.sendGlobalEvent('impactSpawnEffect', { hitPos = impactPos, material = mat, target = self })
            local sfx = (mat == 'DmgSkeleton') and 'Sound/Fx/impact/DmgSkeleton1.wav'
                or ((mat == 'DmgDwemer') and 'Sound/Fx/impact/DmgDwemer1.wav'
                or 'Sound/Fx/impact/Dmg1.wav')
            core.sendGlobalEvent('impactSound', { sound = sfx, object = self, options = { volume = 0.75, pitch = 0.94 + math.random() * 0.12 } })
        else
            pcall(core.sound.playSound3d, 'Health Damage', self)
            pm_fx(impactPos, 'blood', false)
        end
    end

    local maxHp = math.max(1, (health and health.base) or 1)
    local hpRatio = (health and health.current or 0) / maxHp
    local fightStat = (types.NPC.objectIsInstance(self) and types.NPC.stats and types.NPC.stats.ai and types.NPC.stats.ai.fight(self).modified) or 80
    local allowAggroLock = (data.isFirstTarget ~= false) and (hpRatio > 0.20) and (fightStat >= 70)
    if allowAggroLock and not Actor.isDead(self) and data.attacker and data.attacker:isValid() then
        pcall(function()
            local aiIface = require('openmw.interfaces').AI
            local curTarget = aiIface and aiIface.getActiveTarget and aiIface.getActiveTarget('Combat') or nil
            if aiIface and aiIface.startPackage and curTarget ~= data.attacker then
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
        PM_SyncBetaFlags = function(f) if f then betaFlags = f end end,
        WeaponCleave_TakeHit = onTakeCleaveHit,
        WeaponCleave_Parried = onParried,
        PM_BladeClashResult = function(data)
            if Actor.isDead(self) or not data then return end
            pcall(animation.playBlended, self, 'hit1', { loops = 0, priority = animation.PRIORITY.Hit })
            pm_pushActorAway(data.attacker, data.pushDist or 32)
            local fat = Actor.stats.dynamic.fatigue(self)
            local drain = data.fatigueDrain or (data.wonByPlayer and 28 or 12)
            if fat then fat.current = math.max(0, fat.current - drain) end
            if (data.chipDmg or 0) > 0 then
                local hp = Actor.stats.dynamic.health(self)
                if hp then hp.current = math.max(1, hp.current - data.chipDmg) end
            end
            if data.wonByPlayer then
                pm_applyPoiseDamage(24, data.attacker, self.position + util.vector3(0, 0, 96))
            end
        end,
        PM_HandleShove = function(data)
            if Actor.isDead(self) or not data then return end
            pm_pushActorAway(data.attacker, data.pushDist or 40)
            pm_applyPoiseDamage(data.poiseDamage or 28, data.attacker, self.position + util.vector3(0, 0, 86))
            pm_checkSpellCastInterrupt(data.attacker, 26)
        end,
    }
}
