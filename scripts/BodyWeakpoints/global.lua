local pm_shieldDummyRecordId = nil
local types = require('openmw.types')
local util = require('openmw.util')
local world = require('openmw.world')
local core = require('openmw.core')

local BURDEN_MAGNITUDE = 1000
local BURDEN_DURATION = 5
local burdenSpellId = nil

local WEAKNESS_MAGNITUDE = 25
local WEAKNESS_DURATION = 2
local headWeaknessSpellId = nil

local function ensureBurdenSpell()
    if burdenSpellId and core.magic.spells.records[burdenSpellId] then
        return burdenSpellId
    end
    local draft = core.magic.spells.createRecordDraft({
        name = 'Leg Injury (Burden)',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {
            {
                id = core.magic.EFFECT_TYPE.Burden,
                range = core.magic.RANGE.Self,
                duration = BURDEN_DURATION,
                magnitudeMin = BURDEN_MAGNITUDE,
                magnitudeMax = BURDEN_MAGNITUDE,
            }
        }
    })
    burdenSpellId = world.createRecord(draft).id
    return burdenSpellId
end

local function ensureHeadWeaknessSpell()
    if headWeaknessSpellId and core.magic.spells.records[headWeaknessSpellId] then
        return headWeaknessSpellId
    end
    local draft = core.magic.spells.createRecordDraft({
        name = 'Concussion (Weakness to Normal Weapons)',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {
            {
                id = core.magic.EFFECT_TYPE.WeaknessToNormalWeapons,
                range = core.magic.RANGE.Self,
                duration = WEAKNESS_DURATION,
                magnitudeMin = WEAKNESS_MAGNITUDE,
                magnitudeMax = WEAKNESS_MAGNITUDE,
            }
        }
    })
    headWeaknessSpellId = world.createRecord(draft).id
    return headWeaknessSpellId
end

local function onDisarmActor(data)
    local target = data.target or data.player
    local weapon = data.weapon
    if not target or not target:isValid() then return end
    if not weapon or not weapon:isValid() then return end

    local yaw = target.rotation:getYaw()
    local dropOffset = util.vector3(math.sin(yaw) * 35, math.cos(yaw) * 35, 10)
    if not target.cell then return end
    weapon:teleport(target.cell, target.position + dropOffset)
    if not types.Player.objectIsInstance(target) then
        target:sendEvent('BodyWeakpoints_DisarmedWeaponInfo', { weapon = weapon })
    end
end

local function onLegBurden(data)
    local target = data.target or data.player
    if not target or not target:isValid() then return end
    target:sendEvent('BodyWeakpoints_ApplyBurden', { spellId = ensureBurdenSpell() })
end

local function onHeadWeakness(data)
    local target = data.target or data.player
    if not target or not target:isValid() then return end
    target:sendEvent('BodyWeakpoints_ApplyHeadWeakness', { spellId = ensureHeadWeaknessSpell() })
end

return {
    engineHandlers = {
        onSave = function()
            return {
                burdenSpellId = burdenSpellId,
                headWeaknessSpellId = headWeaknessSpellId,
            }
        end,
        onLoad = function(data)
            if data then
                if data.burdenSpellId then
                    burdenSpellId = data.burdenSpellId
                end
                if data.headWeaknessSpellId then
                    headWeaknessSpellId = data.headWeaknessSpellId
                end
            end
        end,
    },
    eventHandlers = {
        BodyWeakpoints_Disarm = onDisarmActor,
        BodyWeakpoints_PickupWeapon = function(data)
            local target = data and data.target
            local weapon = data and data.weapon
            if not target or not target:isValid() or types.Actor.isDead(target) or not types.NPC.objectIsInstance(target) then return end
            if not weapon or not weapon:isValid() or weapon.cell ~= target.cell then return end
            if (weapon.position - target.position):length() > 140 then return end
            pcall(function()
                weapon:moveInto(types.Actor.inventory(target))
                local eq = types.Actor.getEquipment(target)
                if not eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] then
                    eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] = weapon
                    types.Actor.setEquipment(target, eq)
                end
            end)
        end,
        BodyWeakpoints_RequestBurden = onLegBurden,
        BodyWeakpoints_RequestHeadWeakness = onHeadWeakness,
        PM_SetUnarmedShieldDummy = function(data)
            local target = data and data.target
            if not target or not target:isValid() then return end
            local inv = types.Actor.inventory(target)
            if not inv then return end
            if data.enable then
                if not pm_shieldDummyRecordId and world.createRecord and types.Weapon and types.Weapon.createRecordDraft then
                    local okR, rec = pcall(function()
                        return world.createRecord(types.Weapon.createRecordDraft({
                            name = 'Guard',
                            type = types.Weapon.TYPE.ShortBladeOneHand,
                            model = '',
                            weight = 0.0,
                            value = 0,
                            health = 100,
                            speed = 1.0,
                            reach = 0.01,
                        }))
                    end)
                    if okR and rec and rec.id then pm_shieldDummyRecordId = rec.id end
                end
                if pm_shieldDummyRecordId then
                    local eq = types.Actor.getEquipment(target)
                    if not eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] then
                        local item = inv:find(pm_shieldDummyRecordId)
                        if not item then
                            local okC, created = pcall(world.createObject, pm_shieldDummyRecordId, 1)
                            if okC and created then
                                created:moveInto(inv)
                                item = created
                            end
                        end
                        if item and item:isValid() then
                            eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] = item
                            pcall(types.Actor.setEquipment, target, eq)
                        end
                    end
                end
            else
                if pm_shieldDummyRecordId then
                    local eq = types.Actor.getEquipment(target)
                    local curR = eq[types.Actor.EQUIPMENT_SLOT.CarriedRight]
                    if curR and curR:isValid() and curR.recordId == pm_shieldDummyRecordId then
                        eq[types.Actor.EQUIPMENT_SLOT.CarriedRight] = nil
                        pcall(types.Actor.setEquipment, target, eq)
                    end
                    local item = inv:find(pm_shieldDummyRecordId)
                    if item and item:isValid() then pcall(function() item:remove() end) end
                end
            end
        end,
    }
}
