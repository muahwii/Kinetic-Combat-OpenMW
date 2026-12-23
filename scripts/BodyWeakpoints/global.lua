local pm_staticShieldRecords = {}
local pm_activeVisualShieldObj = nil
local pm_activeVisualShieldModel = nil

local function pm_syncVisualShieldMesh(data)
    if not data or not data.enable or not data.model or data.model == '' or not data.cell or not data.pos then
        if pm_activeVisualShieldObj and pm_activeVisualShieldObj:isValid() then
            pcall(function() pm_activeVisualShieldObj:remove() end)
        end
        pm_activeVisualShieldObj = nil
        pm_activeVisualShieldModel = nil
        return
    end
    local modelKey = string.lower(data.model)
    local recId = pm_staticShieldRecords[modelKey]
    if not recId and world.createRecord and types.Static and types.Static.createRecordDraft then
        local okR, rec = pcall(function()
            return world.createRecord(types.Static.createRecordDraft({
                model = data.model,
            }))
        end)
        if okR and rec and rec.id then
            recId = rec.id
            pm_staticShieldRecords[modelKey] = recId
        end
    end
    if not recId then return end

    if pm_activeVisualShieldObj and pm_activeVisualShieldObj:isValid() and pm_activeVisualShieldModel ~= modelKey then
        pcall(function() pm_activeVisualShieldObj:remove() end)
        pm_activeVisualShieldObj = nil
    end

    if not pm_activeVisualShieldObj or not pm_activeVisualShieldObj:isValid() then
        local okC, obj = pcall(world.createObject, recId, 1)
        if okC and obj then
            pm_activeVisualShieldObj = obj
            pm_activeVisualShieldModel = modelKey
        end
    end

    if pm_activeVisualShieldObj and pm_activeVisualShieldObj:isValid() then
        pcall(function()
            pm_activeVisualShieldObj:teleport(data.cell, data.pos, data.rot)
        end)
    end
end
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
    local dropPos = target.position + util.vector3(math.sin(yaw) * 35, math.cos(yaw) * 35, 2)
    if not target.cell then return end
    if world.findGroundPos then
        local okG, gPos = pcall(world.findGroundPos, target.cell, dropPos + util.vector3(0, 0, 48))
        if okG and gPos then dropPos = gPos + util.vector3(0, 0, 2) end
    end
    weapon:teleport(target.cell, dropPos)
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
        PM_DamageArmorCondition = function(data)
            local item = data and data.item
            local wear = (data and data.wear) or 0
            if not item or not item:isValid() or wear <= 0 then return end
            pcall(function()
                local idata = types.Item.itemData(item)
                if idata and idata.condition and idata.condition > 0 then
                    idata.condition = math.max(0, idata.condition - wear)
                end
            end)
        end,
        PM_SyncVisualShieldMesh = pm_syncVisualShieldMesh,
        PM_SetUnarmedShieldDummy = function(data)
            local target = data and data.target
            if not target or not target:isValid() then return end
            local inv = types.Actor.inventory(target)
            if not inv then return end
            if data.enable then
                if not pm_shieldDummyRecordId and world.createRecord and types.Weapon and types.Weapon.createRecordDraft then
                    local okR, rec = pcall(function()
                        return world.createRecord(types.Weapon.createRecordDraft({
                            name = 'Shield Brace',
                            type = types.Weapon.TYPE.ShortBladeOneHand,
                            model = 'meshes\\w\\w_iron_dagger.nif',
                            weight = 0.0,
                            value = 0,
                            health = 100,
                            speed = 1.0,
                            reach = 0.01,
                            chopMinDamage = 0,
                            chopMaxDamage = 0,
                            slashMinDamage = 0,
                            slashMaxDamage = 0,
                            thrustMinDamage = 0,
                            thrustMaxDamage = 0,
                        }))
                    end)
                    if okR and rec and rec.id then
                        pm_shieldDummyRecordId = rec.id
                    else
                        print('[BodyWeakpoints] Shield Brace draft error: ' .. tostring(rec))
                    end
                end
                if pm_shieldDummyRecordId then
                    local item = inv:find(pm_shieldDummyRecordId)
                    if not item then
                        local okC, created = pcall(world.createObject, pm_shieldDummyRecordId, 1)
                        if okC and created then
                            created:moveInto(inv)
                            item = created
                        end
                    end
                    if item and item:isValid() then
                        pcall(function() item:setScale(0.001) end)
                        target:sendEvent('PM_DummyEquippedReady', { item = item, recordId = pm_shieldDummyRecordId })
                    end
                end
            else
                if pm_shieldDummyRecordId then
                    local item = inv:find(pm_shieldDummyRecordId)
                    if item and item:isValid() then pcall(function() item:remove() end) end
                end
            end
        end,
    }
}
