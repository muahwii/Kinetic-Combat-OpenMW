local world = require('openmw.world')
local core = require('openmw.core')
local util = require('openmw.util')

local dragSpellIds = {}
local traumaSpellIds = {}
local hitstopTimer = 0.0
local pm_hasExternalHitstop = false
if core.contentFiles and core.contentFiles.list then
    for _, cf in ipairs(core.contentFiles.list) do
        local low = tostring(cf):lower()
        if string.find(low, 'hitstop', 1, true) or string.find(low, 'hitreaction', 1, true) then
            pm_hasExternalHitstop = true
            break
        end
    end
end

local function getDragSpell(stacks, slowPerStack)
    local key = math.min(4, math.max(1, stacks))
    local slowAmount = math.max(0, math.floor(key * (slowPerStack or 12)))
    if slowAmount <= 0 then return nil end
    local cacheKey = tostring(key) .. '_' .. tostring(slowAmount)
    if dragSpellIds[cacheKey] then return dragSpellIds[cacheKey] end
    local draft = core.magic.spells.createRecordDraft({
        name = 'Cleave Follow-Through (' .. tostring(key) .. ')',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {{ id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'speed', range = core.magic.RANGE.Self, duration = 1, magnitudeMin = slowAmount, magnitudeMax = slowAmount }}
    })
    dragSpellIds[cacheKey] = world.createRecord(draft).id
    return dragSpellIds[cacheKey]
end

local function getTraumaSpell(kind, mag, dur)
    local m = math.max(1, math.floor(mag or 10))
    local d = math.max(1, math.floor(dur or 8))
    local cacheKey = tostring(kind) .. '_' .. tostring(m) .. '_' .. tostring(d)
    if traumaSpellIds[cacheKey] then return traumaSpellIds[cacheKey] end
    local effects = {}
    if kind == 'weapon_arm' then
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainSkill, skill = 'longblade', range = core.magic.RANGE.Self, duration = d, magnitudeMin = m, magnitudeMax = m })
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'strength', range = core.magic.RANGE.Self, duration = d, magnitudeMin = math.max(1, math.floor(m * 0.7)), magnitudeMax = math.max(1, math.floor(m * 0.7)) })
    elseif kind == 'shield_arm' then
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainSkill, skill = 'block', range = core.magic.RANGE.Self, duration = d, magnitudeMin = m, magnitudeMax = m })
    elseif kind == 'leg' then
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'speed', range = core.magic.RANGE.Self, duration = d, magnitudeMin = m, magnitudeMax = m })
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'agility', range = core.magic.RANGE.Self, duration = d, magnitudeMin = math.max(1, math.floor(m * 0.5)), magnitudeMax = math.max(1, math.floor(m * 0.5)) })
    elseif kind == 'head' then
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'agility', range = core.magic.RANGE.Self, duration = d, magnitudeMin = m, magnitudeMax = m })
        table.insert(effects, { id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'willpower', range = core.magic.RANGE.Self, duration = d, magnitudeMin = m, magnitudeMax = m })
    end
    if #effects == 0 then return nil end
    local draft = core.magic.spells.createRecordDraft({ name = 'Limb Trauma (' .. tostring(kind) .. ')', type = core.magic.SPELL_TYPE.Spell, cost = 0, effects = effects })
    traumaSpellIds[cacheKey] = world.createRecord(draft).id
    return traumaSpellIds[cacheKey]
end

local function onApplySwingDrag(data)
    if not data or not data.player or not data.player:isValid() then return end
    local spellId = getDragSpell(data.extraHits or 1, data.slowPerStack)
    if spellId then data.player:sendEvent('WeaponCleave_ReceiveDrag', { spellId = spellId }) end
end

local function onApplyTraumaSpell(data)
    if not data or not data.target or not data.target:isValid() then return end
    local spellId = getTraumaSpell(data.kind, data.magnitude, data.duration)
    if spellId then data.target:sendEvent('PM_ReceiveTraumaSpell', { spellId = spellId, kind = data.kind }) end
end

local function spawnHitReactionSparks(pos, scale)
    if not pos or not world.vfx or type(world.vfx.spawn) ~= 'function' then return end
    local s = scale or 0.75
    pcall(world.vfx.spawn, 'meshes\\e\\magic_hit_shock.nif', pos, { scale = s })
    pcall(world.vfx.spawn, 'meshes\\e\\magic_spark_shock.nif', pos + util.vector3(0, 0, 4), { scale = s * 0.85 })
end

local function onKineticFX(data)
    if not data or not data.pos then return end
    local pos, fxType = data.pos, data.fxType or 'plate'
    local allowSparks, allowHitstop = (data.sparks ~= false), (data.hitstop == true)
    if fxType == 'clash' then
        if allowSparks then spawnHitReactionSparks(pos, 1.05) end
        if core.sound and core.sound.playSound3d then
            pcall(core.sound.playSound3d, 'Item Weapon Longblade Up', pos, { volume = 1.0, pitch = 1.28 })
            pcall(core.sound.playSound3d, 'Heavy Armor Hit', pos, { volume = 0.95, pitch = 1.18 })
        end
    elseif fxType == 'shield_skim' then
        if allowSparks then spawnHitReactionSparks(pos, 0.85) end
        if core.sound and core.sound.playSound3d then pcall(core.sound.playSound3d, 'Heavy Armor Hit', pos, { volume = 0.90, pitch = 1.32 }) end
    elseif fxType == 'plate' then
        if allowSparks then spawnHitReactionSparks(pos, 0.75) end
        if core.sound and core.sound.playSound3d then pcall(core.sound.playSound3d, 'Heavy Armor Hit', pos, { volume = 0.85, pitch = 1.05 }) end
    elseif fxType == 'handle_thud' then
        if core.sound and core.sound.playSound3d then
            pcall(core.sound.playSound3d, 'Hand To Hand Hit', pos, { volume = 1.0, pitch = 0.72 })
            pcall(core.sound.playSound3d, 'Light Armor Hit', pos, { volume = 0.85, pitch = 0.68 })
        end
    elseif fxType == 'poise_break' then
        if allowSparks then spawnHitReactionSparks(pos, 0.95) end
        if core.sound and core.sound.playSound3d then
            pcall(core.sound.playSound3d, 'Heavy Armor Hit', pos, { volume = 1.0, pitch = 0.82 })
            pcall(core.sound.playSound3d, 'Hand To Hand Hit 2', pos, { volume = 0.95, pitch = 0.85 })
        end
    elseif fxType == 'spell_interrupt' then
        if allowSparks then spawnHitReactionSparks(pos, 0.90) end
        if core.sound and core.sound.playSound3d then
            pcall(core.sound.playSound3d, 'Spell Failure Alteration', pos, { volume = 1.0, pitch = 0.95 })
            pcall(core.sound.playSound3d, 'Hand To Hand Hit', pos, { volume = 0.90, pitch = 0.80 })
        end
    elseif fxType == 'slip_counter' then
        if core.sound and core.sound.playSound3d then pcall(core.sound.playSound3d, 'SwishM', pos, { volume = 0.95, pitch = 1.35 }) end
    end
    if allowHitstop and (not pm_hasExternalHitstop) and world.setSimulationTimeScale then
        hitstopTimer = 0.025
        pcall(world.setSimulationTimeScale, 0.08)
    end
end

local burdenSpellIds = {}
local function getBurdenSpell(slowAmt)
    local m = math.min(18, math.max(1, math.floor(slowAmt or 6)))
    if burdenSpellIds[m] then return burdenSpellIds[m] end
    local draft = core.magic.spells.createRecordDraft({
        name = 'Drawn Weapon Weight (' .. tostring(m) .. ')',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {{ id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'speed', range = core.magic.RANGE.Self, duration = 2, magnitudeMin = m, magnitudeMax = m }}
    })
    burdenSpellIds[m] = world.createRecord(draft).id
    return burdenSpellIds[m]
end

local function onSetWeaponBurden(data)
    if not data or not data.player or not data.player:isValid() then return end
    local spellId = getBurdenSpell(data.slowAmt)
    if spellId then data.player:sendEvent('PM_ReceiveWeaponBurden', { spellId = spellId }) end
end

local function onPushActor(data)
    if not data or not data.actor or not data.actor:isValid() or not data.pos then return end
    pcall(function() data.actor:teleport(data.actor.cell, data.pos) end)
end

return {
    engineHandlers = {
        onUpdate = function(dt)
            if hitstopTimer > 0 then
                local realStep = math.max(0.004, dt / 0.08)
                hitstopTimer = hitstopTimer - realStep
                if hitstopTimer <= 0 then
                    hitstopTimer = 0
                    if world.setSimulationTimeScale then pcall(world.setSimulationTimeScale, 1.0) end
                end
            end
        end,
        onSave = function() local burdenSpellIds = {}
local function getBurdenSpell(slowAmt)
    local m = math.min(18, math.max(1, math.floor(slowAmt or 6)))
    if burdenSpellIds[m] then return burdenSpellIds[m] end
    local draft = core.magic.spells.createRecordDraft({
        name = 'Drawn Weapon Weight (' .. tostring(m) .. ')',
        type = core.magic.SPELL_TYPE.Spell,
        cost = 0,
        effects = {{ id = core.magic.EFFECT_TYPE.DrainAttribute, attribute = 'speed', range = core.magic.RANGE.Self, duration = 2, magnitudeMin = m, magnitudeMax = m }}
    })
    burdenSpellIds[m] = world.createRecord(draft).id
    return burdenSpellIds[m]
end

local function onSetWeaponBurden(data)
    if not data or not data.player or not data.player:isValid() then return end
    local spellId = getBurdenSpell(data.slowAmt)
    if spellId then data.player:sendEvent('PM_ReceiveWeaponBurden', { spellId = spellId }) end
end

local function onPushActor(data)
    if not data or not data.actor or not data.actor:isValid() or not data.pos then return end
    pcall(function() data.actor:teleport(data.actor.cell, data.pos) end)
end

return { dragSpellIds = dragSpellIds, traumaSpellIds = traumaSpellIds } end,
        onLoad = function(d)
            if world.setSimulationTimeScale then pcall(world.setSimulationTimeScale, 1.0) end
            if d and d.dragSpellIds then dragSpellIds = d.dragSpellIds end
            if d and d.traumaSpellIds then traumaSpellIds = d.traumaSpellIds end
        end,
    },
    eventHandlers = {
        WeaponCleave_ApplySwingDrag = onApplySwingDrag,
        PM_ApplyTraumaSpell = onApplyTraumaSpell,
        PM_KineticFX = onKineticFX,
        PM_PushActor = onPushActor,
        PM_SetWeaponBurden = onSetWeaponBurden,
    }
}
