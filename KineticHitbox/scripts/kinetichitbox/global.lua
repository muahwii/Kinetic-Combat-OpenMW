local world = require('openmw.world')
local core = require('openmw.core')
local util = require('openmw.util')

local traumaSpellIds = {}

local function getTraumaSpell(kind, magnitude, duration)
    local mag = math.max(1, math.floor(magnitude))
    local dur = math.max(2, math.floor(duration or 8))
    local key = kind .. '_' .. tostring(mag) .. '_' .. tostring(dur)
    if traumaSpellIds[key] then
        return traumaSpellIds[key]
    end

    local draft
    if kind == 'concussion' then
        draft = core.magic.spells.createRecordDraft({
            name = 'Concussion (' .. tostring(mag) .. '%)',
            type = core.magic.SPELL_TYPE.Spell,
            cost = 0,
            effects = {
                {
                    id = core.magic.EFFECT_TYPE.WeaknessToNormalWeapons,
                    range = core.magic.RANGE.Self,
                    duration = dur,
                    magnitudeMin = mag,
                    magnitudeMax = mag,
                }
            }
        })
    elseif kind == 'burden' then
        draft = core.magic.spells.createRecordDraft({
            name = 'Crippled Leg (' .. tostring(mag) .. ')',
            type = core.magic.SPELL_TYPE.Spell,
            cost = 0,
            effects = {
                {
                    id = core.magic.EFFECT_TYPE.Burden,
                    range = core.magic.RANGE.Self,
                    duration = dur,
                    magnitudeMin = mag,
                    magnitudeMax = mag,
                }
            }
        })
    end

    if draft then
        traumaSpellIds[key] = world.createRecord(draft).id
    end
    return traumaSpellIds[key]
end

local function onRequestTrauma(data)
    if not data or not data.target or not data.target:isValid() then return end
    local spellId = getTraumaSpell(data.kind, data.magnitude or 25, data.duration or 8)
    if spellId then
        data.target:sendEvent('KineticHitbox_ApplyTraumaSpell', { spellId = spellId })
    end
end

local function onDisarmDrop(data)
    if not data or not data.actor or not data.actor:isValid() then return end
    if not data.weapon or not data.weapon:isValid() then return end
    local yaw = data.actor.rotation:getYaw()
    local dropOffset = util.vector3(math.sin(yaw) * 35, math.cos(yaw) * 35, 10)
    data.weapon:teleport(data.actor.cell, data.actor.position + dropOffset)
end

return {
    engineHandlers = {
        onSave = function()
            return { traumaSpellIds = traumaSpellIds }
        end,
        onLoad = function(d)
            if d and d.traumaSpellIds then
                traumaSpellIds = d.traumaSpellIds
            end
        end,
    },
    eventHandlers = {
        KineticHitbox_RequestTrauma = onRequestTrauma,
        KineticHitbox_DisarmDrop = onDisarmDrop,
    }
}
