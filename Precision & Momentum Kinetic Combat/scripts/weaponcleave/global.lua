local world = require('openmw.world')
local core = require('openmw.core')

local dragSpellIds = {}

local function getDragSpell(stacks, slowPerStack)
    local key = math.min(4, math.max(1, stacks))
    local slowAmount = math.max(0, math.floor(key * (slowPerStack or 12)))
    if slowAmount <= 0 then
        return nil
    end

    local cacheKey = tostring(key) .. '_' .. tostring(slowAmount)
    if dragSpellIds[cacheKey] then
        return dragSpellIds[cacheKey]
    end

    local draft = core.magic.spells.createRecordDraft({
        name = 'Cleave Follow-Through (' .. tostring(key) .. ')',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {
            {
                id = core.magic.EFFECT_TYPE.DrainAttribute,
                attribute = 'speed',
                range = core.magic.RANGE.Self,
                duration = 1,
                magnitudeMin = slowAmount,
                magnitudeMax = slowAmount,
            }
        }
    })
    dragSpellIds[cacheKey] = world.createRecord(draft).id
    return dragSpellIds[cacheKey]
end

local function onApplySwingDrag(data)
    if not data or not data.player or not data.player:isValid() then return end
    local spellId = getDragSpell(data.extraHits or 1, data.slowPerStack)
    if spellId then
        data.player:sendEvent('WeaponCleave_ReceiveDrag', { spellId = spellId })
    end
end

return {
    engineHandlers = {
        onSave = function()
            return { dragSpellIds = dragSpellIds }
        end,
        onLoad = function(d)
            if d and d.dragSpellIds then
                dragSpellIds = d.dragSpellIds
            end
        end,
    },
    eventHandlers = {
        WeaponCleave_ApplySwingDrag = onApplySwingDrag,
    }
}
