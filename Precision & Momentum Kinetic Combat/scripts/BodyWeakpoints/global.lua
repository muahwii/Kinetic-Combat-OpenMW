local util = require('openmw.util')
local world = require('openmw.world')
local core = require('openmw.core')
local types = require('openmw.types')

local BURDEN_MAGNITUDE = 1000
local BURDEN_DURATION = 5
local burdenSpellId = nil

local WEAKNESS_MAGNITUDE = 25
local headWeaknessSpellIds = {}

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

local function ensureHeadWeaknessSpell(dur)
    local d = math.max(1, math.floor((dur or 4) + 0.5))
    local soundDur = math.max(6, d + 6)
    if headWeaknessSpellIds[d] and core.magic.spells.records[headWeaknessSpellIds[d]] then
        return headWeaknessSpellIds[d]
    end
    local draft = core.magic.spells.createRecordDraft({
        name = string.format('Concussion (%ds Blind & %ds Ear Ringing)', d, soundDur),
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {
            {
                id = core.magic.EFFECT_TYPE.WeaknessToNormalWeapons,
                range = core.magic.RANGE.Self,
                duration = d,
                magnitudeMin = WEAKNESS_MAGNITUDE,
                magnitudeMax = WEAKNESS_MAGNITUDE,
            },
            {
                id = core.magic.EFFECT_TYPE.Blind,
                range = core.magic.RANGE.Self,
                duration = d,
                magnitudeMin = 45,
                magnitudeMax = 45,
            },
            {
                id = core.magic.EFFECT_TYPE.Sound,
                range = core.magic.RANGE.Self,
                duration = soundDur,
                magnitudeMin = 75,
                magnitudeMax = 75,
            }
        }
    })
    headWeaknessSpellIds[d] = world.createRecord(draft).id
    return headWeaknessSpellIds[d]
end

local function onDisarmActor(data)
    if not data then return end
    local target = data.target or data.player
    local weapon = data.weapon
    if not target or not target:isValid() then return end
    if not weapon or not weapon:isValid() then return end

    local yaw = target.rotation:getYaw()
    local dropOffset = util.vector3(math.sin(yaw) * 22, math.cos(yaw) * 22, 42)
    if target.cell then pcall(function() weapon:teleport(target.cell, target.position + dropOffset) end) end
end

local function onLegBurden(data)
    local target = data.target or data.player
    if not target or not target:isValid() then return end
    target:sendEvent('BodyWeakpoints_ApplyBurden', { spellId = ensureBurdenSpell() })
end

local function onHeadWeakness(data)
    local target = data.target or data.player
    if not target or not target:isValid() then return end
    target:sendEvent('BodyWeakpoints_ApplyHeadWeakness', { spellId = ensureHeadWeaknessSpell(data.duration) })
end

return {
    engineHandlers = {
        onSave = function()
            return {
                burdenSpellId = burdenSpellId,
                headWeaknessSpellIds = headWeaknessSpellIds,
            }
        end,
        onLoad = function(data)
            if data then
                if data.burdenSpellId then
                    burdenSpellId = data.burdenSpellId
                end
                if data.headWeaknessSpellIds then
                    headWeaknessSpellIds = data.headWeaknessSpellIds
                end
            end
        end,
    },
    eventHandlers = {
        PM_ChipArmorCondition = function(data)
            if not data or not data.actor or not data.actor:isValid() then return end
            local mult = data.multiplier or 0.85
            local eq = types.Actor.getEquipment(data.actor)
            if not eq then return end
            for _, item in pairs(eq) do
                if item and item:isValid() and types.Armor.objectIsInstance(item) then
                    local okD, iData = pcall(types.Item.itemData, item)
                    if okD and iData and iData.condition and iData.condition > 0 then
                        iData.condition = math.max(0, math.floor(iData.condition * mult))
                    end
                end
            end
        end,
        BodyWeakpoints_Disarm = onDisarmActor,
        BodyWeakpoints_RequestBurden = onLegBurden,
        BodyWeakpoints_RequestHeadWeakness = onHeadWeakness,
    }
}
