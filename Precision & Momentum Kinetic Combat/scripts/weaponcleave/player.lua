local self = require('openmw.self')
local nearby = require('openmw.nearby')
local types = require('openmw.types')
local core = require('openmw.core')
local input = require('openmw.input')
local animation = require('openmw.animation')
local storage = require('openmw.storage')

local Actor, Weapon = types.Actor, types.Weapon
local settings = storage.playerSection('SettingsWeaponCleave')

local BASE_REACH = 128
local MIN_DAMAGE = 1

local TWO_HAND_ANIM_GROUPS = {
    'weapontwohand',
    'weapontwowide',
}

local activeSwing = nil
local wasAttackHeld = false
local wasInWeaponStance = false
local stanceReadyTime = 0
local windupStart = 0
local pendingRelease = nil
local lastSwingStartTime = -100

local function getSetting(key, fallback)
    local val = settings:get(key)
    if val == nil then return fallback end
    return val
end

local function isUsePressed()
    local ok, pressed = pcall(input.isActionPressed, input.ACTION.Use)
    if ok then return pressed end
    return (self.controls.use or 0) > 0
end

local function isTwoHandAnimPlaying()
    local anyApiWorked = false
    for _, group in ipairs(TWO_HAND_ANIM_GROUPS) do
        local okPlay, playing = pcall(animation.isPlaying, self, group)
        if okPlay then
            anyApiWorked = true
            if playing then
                return true
            end
        end
    end
    return not anyApiWorked
end

local function normalizeAngle(a)
    while a > math.pi do a = a - (2 * math.pi) end
    while a < -math.pi do a = a + (2 * math.pi) end
    return a
end

local function getReach(weapon)
    local buffer = getSetting('reachBuffer', 30)
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return BASE_REACH + buffer
    end
    local rec = Weapon.record(weapon)
    return (BASE_REACH * ((rec and rec.reach) or 1.0)) + buffer
end

local function isTwoHandedMeleeWeapon(weapon)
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

local function getWeightFactor(weapon)
    if not getSetting('weightScaling', true) then
        return 0.5
    end
    if not weapon or not weapon:isValid() or not Weapon.objectIsInstance(weapon) then
        return 0.5
    end
    local rec = Weapon.record(weapon)
    local weight = (rec and rec.weight) or 30
    return math.min(1.0, math.max(0.0, (weight - 10) / 65))
end

local function getEffectiveDecay(weapon)
    local baseDecay = getSetting('damageDecay', 0.65)
    if not getSetting('weightScaling', true) then
        return baseDecay
    end
    local wf = getWeightFactor(weapon)
    local adjusted = baseDecay + ((wf - 0.5) * 0.36)
    return math.min(0.92, math.max(0.20, adjusted))
end

local function getEffectiveSlowAndFatigue(weapon)
    local baseFatigue = getSetting('fatiguePerHit', 5)
    local baseSlow = getSetting('slowPerStack', 12)
    if not getSetting('weightScaling', true) then
        return baseFatigue, baseSlow
    end
    local wf = getWeightFactor(weapon)
    local heavyMult = 0.70 + (wf * 0.80)
    return math.max(1, math.floor(baseFatigue * heavyMult + 0.5)),
           math.max(0, math.floor(baseSlow * heavyMult + 0.5))
end

local function getWhiffBaseDamage(weapon, charge)
    local rec = (weapon and weapon:isValid() and Weapon.objectIsInstance(weapon)) and Weapon.record(weapon) or nil
    if not rec then
        return 6
    end
    local minDmg = rec.slashMinDamage or rec.chopMinDamage or rec.thrustMinDamage or 4
    local maxDmg = rec.slashMaxDamage or rec.chopMaxDamage or rec.thrustMaxDamage or minDmg
    return math.max(4, math.floor(minDmg + ((maxDmg - minDmg) * charge)))
end

local function isInSweptArc(targetYaw, prevYaw, currYaw, coneCos)
    local halfCone = math.acos(math.max(-1, math.min(1, coneCos)))
    if math.abs(normalizeAngle(targetYaw - currYaw)) <= halfCone then
        return true
    end
    local delta = normalizeAngle(currYaw - prevYaw)
    if math.abs(delta) > 0.01 then
        local rel = normalizeAngle(targetYaw - prevYaw)
        if delta > 0 then
            return rel >= -halfCone and rel <= (delta + halfCone)
        else
            return rel <= halfCone and rel >= (delta - halfCone)
        end
    end
    return false
end

local function finishSwing()
    if not activeSwing then return end
    local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(activeSwing.weapon)
    if activeSwing.extraHits > 0 or activeSwing.blocked then
        local totalDrag = activeSwing.extraHits + (activeSwing.blocked and 1 or 0)
        local fatigue = Actor.stats.dynamic.fatigue(self)
        fatigue.current = math.max(0, fatigue.current - (totalDrag * fatiguePerHit))
        core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
            player = self,
            extraHits = totalDrag,
            slowPerStack = slowPerStack,
        })
    end
    activeSwing = nil
end

local function onCleaveTrigger(data)
    if not getSetting('enabled', true) then return end

    local weapon = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not isTwoHandedMeleeWeapon(weapon) then return end

    local dmg = data.rawDamage or 0
    if dmg <= 0 then return end

    pendingRelease = nil
    local now = core.getSimulationTime()
    local window = getSetting('swingWindow', 0.40)

    if activeSwing and activeSwing.isWhiffStart and now < activeSwing.endTime then
        activeSwing.isWhiffStart = false
        activeSwing.hasFirstTarget = true
        activeSwing.currentDamage = dmg
        activeSwing.hitIds[data.primaryTargetId] = true
        return
    end

    local cooldown = getSetting('swingCooldown', 1.0)
    if (now - lastSwingStartTime) < cooldown then
        return
    end

    lastSwingStartTime = now
    activeSwing = {
        endTime = now + window,
        weapon = weapon,
        currentDamage = dmg,
        decayRate = getEffectiveDecay(weapon),
        maxRange = getReach(weapon),
        prevYaw = self.rotation:getYaw(),
        extraHits = 0,
        hasFirstTarget = true,
        blocked = false,
        hitIds = {
            [self.id] = true,
            [data.primaryTargetId] = true,
        },
    }
end

local function onShieldBlocked()
    if not getSetting('enabled', true) then return end
    if not getSetting('shieldStopsCleave', true) then return end

    local weapon = Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight)
    if not isTwoHandedMeleeWeapon(weapon) and not activeSwing then return end

    pendingRelease = nil
    if activeSwing then
        activeSwing.blocked = true
        finishSwing()
    else
        local fatiguePerHit, slowPerStack = getEffectiveSlowAndFatigue(weapon)
        local fatigue = Actor.stats.dynamic.fatigue(self)
        fatigue.current = math.max(0, fatigue.current - fatiguePerHit)
        core.sendGlobalEvent('WeaponCleave_ApplySwingDrag', {
            player = self,
            extraHits = 1,
            slowPerStack = slowPerStack,
        })
    end
end

local function onUpdate(dt)
    if not getSetting('enabled', true) then
        activeSwing = nil
        wasAttackHeld = false
        pendingRelease = nil
        return
    end

    local now = core.getSimulationTime()
    local inWeaponStance = (Actor.getStance(self) == Actor.STANCE.Weapon)

    if inWeaponStance and not wasInWeaponStance then
        stanceReadyTime = now + 0.25
    end
    wasInWeaponStance = inWeaponStance

    local weapon = inWeaponStance and Actor.getEquipment(self, Actor.EQUIPMENT_SLOT.CarriedRight) or nil
    local validTwoHander = isTwoHandedMeleeWeapon(weapon)

    if not validTwoHander or now < stanceReadyTime then
        if activeSwing and not validTwoHander then finishSwing() end
        wasAttackHeld = false
        pendingRelease = nil
        return
    end

    local held = isUsePressed()

    if held then
        pendingRelease = nil
        if not wasAttackHeld then
            windupStart = now
        end
    elseif wasAttackHeld and not held then
        local cooldown = getSetting('swingCooldown', 1.0)
        if getSetting('allowWhiffDrag', true) and (now - lastSwingStartTime) >= cooldown then
            local charge = math.min(1.0, math.max(0.35, (now - windupStart) / 0.65))
            pendingRelease = {
                expires = now + 0.12,
                charge = charge,
            }
        end
    end
    wasAttackHeld = held

    if pendingRelease and not held then
        if now > pendingRelease.expires or activeSwing then
            pendingRelease = nil
        elseif isTwoHandAnimPlaying() then
            local baseDmg = getWhiffBaseDamage(weapon, pendingRelease.charge)

            lastSwingStartTime = now
            activeSwing = {
                endTime = now + getSetting('swingWindow', 0.40),
                weapon = weapon,
                currentDamage = baseDmg,
                decayRate = getEffectiveDecay(weapon),
                maxRange = getReach(weapon),
                prevYaw = self.rotation:getYaw(),
                extraHits = 0,
                hasFirstTarget = false,
                blocked = false,
                hitIds = { [self.id] = true },
                isWhiffStart = true,
            }
            pendingRelease = nil
        end
    end

    if not activeSwing then return end

    local maxExtraHits = getSetting('maxExtraHits', 4)
    if (activeSwing.weapon and not activeSwing.weapon:isValid())
       or now >= activeSwing.endTime
       or activeSwing.blocked
       or activeSwing.extraHits >= maxExtraHits then
        finishSwing()
        return
    end

    local coneCos = getSetting('bladeArcCos', 0.88)
    local currYaw = self.rotation:getYaw()
    local prevYaw = activeSwing.prevYaw or currYaw
    local myPos = self.position
    local hits = {}

    for _, actor in ipairs(nearby.actors) do
        if not activeSwing.hitIds[actor.id]
           and actor:isValid()
           and not Actor.isDead(actor) then

            local dx = actor.position.x - myPos.x
            local dy = actor.position.y - myPos.y
            local dz = math.abs(actor.position.z - myPos.z)
            local dist = math.sqrt(dx * dx + dy * dy)

            if dist > 0 and dist <= activeSwing.maxRange and dz <= 95 then
                local targetYaw = math.atan2(dx, dy)
                if isInSweptArc(targetYaw, prevYaw, currYaw, coneCos) then
                    table.insert(hits, {
                        actor = actor,
                        sweepOrder = math.abs(normalizeAngle(targetYaw - prevYaw)),
                    })
                end
            end
        end
    end

    activeSwing.prevYaw = currYaw
    if #hits == 0 then return end

    table.sort(hits, function(a, b) return a.sweepOrder < b.sweepOrder end)

    local decay = activeSwing.decayRate or getSetting('damageDecay', 0.65)
    local nonLethal = getSetting('nonLethalSecondary', true)

    for _, entry in ipairs(hits) do
        if activeSwing.blocked or activeSwing.extraHits >= maxExtraHits then break end

        activeSwing.hitIds[entry.actor.id] = true

        local isFirstTargetOfSwing = not activeSwing.hasFirstTarget
        if isFirstTargetOfSwing then
            activeSwing.hasFirstTarget = true
            activeSwing.isWhiffStart = false
        else
            activeSwing.currentDamage = activeSwing.currentDamage * decay
            activeSwing.extraHits = activeSwing.extraHits + 1
        end

        local dmg = math.floor(activeSwing.currentDamage)
        if dmg < MIN_DAMAGE then
            finishSwing()
            return
        end

        entry.actor:sendEvent('WeaponCleave_TakeHit', {
            attacker = self,
            weapon = (activeSwing.weapon and activeSwing.weapon:isValid()) and activeSwing.weapon or nil,
            damage = dmg,
            isFirstTarget = isFirstTargetOfSwing,
            nonLethal = nonLethal,
        })
    end
end

local function reset()
    activeSwing = nil
    wasAttackHeld = false
    wasInWeaponStance = false
    stanceReadyTime = 0
    windupStart = 0
    pendingRelease = nil
    lastSwingStartTime = -100
end

return {
    engineHandlers = {
        onUpdate = onUpdate,
        onLoad = reset,
        onInit = reset,
    },
    eventHandlers = {
        WeaponCleave_Trigger = onCleaveTrigger,
        WeaponCleave_ShieldBlocked = onShieldBlocked,
        WeaponCleave_ReceiveDrag = function(data)
            if data and data.spellId then
                Actor.activeSpells(self):add({ id = data.spellId, effects = { 0 } })
            end
        end,
    }
}
