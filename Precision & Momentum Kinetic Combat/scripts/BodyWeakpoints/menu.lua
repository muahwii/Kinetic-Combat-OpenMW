local I = require('openmw.interfaces')

I.Settings.registerPage({
    key = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = 'Precision & Momentum',
    description = 'Unified kinetic combat overhaul: active weapon cleave, weapon-class armor physics, directional shield blocking, and compact 3D hit zones.',
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsGeneral',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = 'General & Rate Limiting',
    permanentStorage = true,
    settings = {
        {
            key = 'combatPreset',
            renderer = 'select',
            name = 'Combat Feel Preset',
            description = 'Applies balanced damage, armor mitigation, proc rate, and cleave scaling profiles.',
            default = 'standard',
            argument = {
                l10n = 'PrecisionAndMomentum',
                items = { 'standard', 'brutal', 'tactical', 'arcade' },
            },
        },
                {
            key = 'showMessages',
            renderer = 'checkbox',
            name = 'Show Combat Messages',
            description = 'Displays on-screen HUD messages for weakpoint hits, parries, concussions, and limb procs.',
            default = true,
        },
        {
            key = 'enabled',
            renderer = 'checkbox',
            name = 'Enable BodyWeakpoints',
            default = true,
        },
        {
            key = 'maxProcsPerMin',
            renderer = 'number',
            name = 'Max Weakpoint Procs Per Minute',
            description = 'Caps how many status debuffs can trigger in any 60-second window.',
            default = 4,
            argument = { integer = true, min = 1, max = 60 },
        },
        {
            key = 'procCooldown',
            renderer = 'number',
            name = 'Cooldown Between Procs (Seconds)',
            default = 4.0,
            argument = { min = 0.0, max = 30.0 },
        },
        {
            key = 'headSwingLockout',
            renderer = 'number',
            name = 'Head Hit Swing Buffer',
            description = 'Number of incoming swings after a headshot before another head hit can roll.',
            default = 2,
            argument = { integer = true, min = 0, max = 10 },
        },
    },
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsProcs',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = 'Proc Chances & Armor Mitigation',
    permanentStorage = true,
    settings = {
        {
            key = 'combatPreset',
            renderer = 'select',
            name = 'Combat Feel Preset',
            description = 'Applies balanced damage, armor mitigation, proc rate, and cleave scaling profiles.',
            default = 'standard',
            argument = {
                l10n = 'PrecisionAndMomentum',
                items = { 'standard', 'brutal', 'tactical', 'arcade' },
            },
        },
        {
            key = 'headProcChance',
            renderer = 'number',
            name = 'Headshot Proc Chance (%)',
            default = 15,
            argument = { integer = true, min = 0, max = 100 },
        },
        {
            key = 'armProcChance',
            renderer = 'number',
            name = 'Arm Hit Disarm Chance (%)',
            default = 20,
            argument = { integer = true, min = 0, max = 100 },
        },
        {
            key = 'legProcChance',
            renderer = 'number',
            name = 'Leg Hit Burden Chance (%)',
            default = 25,
            argument = { integer = true, min = 0, max = 100 },
        },
        {
            key = 'slotArReduction',
            renderer = 'number',
            name = 'Slot AR Damage Reduction (%)',
            description = 'Percentage of the struck body slot AR subtracted directly from hit damage.',
            default = 15,
            argument = { integer = true, min = 0, max = 100 },
        },
        {
            key = 'slotArBlockMax',
            renderer = 'number',
            name = 'Max Armor Debuff Block Chance (%)',
            default = 65,
            argument = { integer = true, min = 0, max = 100 },
        },
    },
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsDebuffs',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = 'Weakpoint Debuff Values',
    permanentStorage = true,
    settings = {
        {
            key = 'combatPreset',
            renderer = 'select',
            name = 'Combat Feel Preset',
            description = 'Applies balanced damage, armor mitigation, proc rate, and cleave scaling profiles.',
            default = 'standard',
            argument = {
                l10n = 'PrecisionAndMomentum',
                items = { 'standard', 'brutal', 'tactical', 'arcade' },
            },
        },
        {
            key = 'headDmgMult',
            renderer = 'number',
            name = 'Headshot Damage Multiplier',
            default = 1.75,
            argument = { min = 1.0, max = 5.0 },
        },
        {
            key = 'headBlindAlpha',
            renderer = 'number',
            name = 'Headshot Blind Darkness (0.0 - 1.0)',
            default = 0.45,
            argument = { min = 0.0, max = 0.95 },
        },
        {
            key = 'headIntPenalty',
            renderer = 'number',
            name = 'Headshot Intelligence Penalty',
            default = 10,
            argument = { integer = true, min = 0, max = 50 },
        },
        {
            key = 'headDuration',
            renderer = 'number',
            name = 'Headshot Concussion Duration (Seconds)',
            default = 2.0,
            argument = { min = 0.5, max = 15.0 },
        },
        {
            key = 'armDmgMult',
            renderer = 'number',
            name = 'Arm Hit Damage Multiplier',
            default = 0.85,
            argument = { min = 0.25, max = 2.0 },
        },
        {
            key = 'legDmgMult',
            renderer = 'number',
            name = 'Leg Hit Damage Multiplier',
            default = 1.0,
            argument = { min = 0.25, max = 2.0 },
        },
    },
})

local storage = require('openmw.storage')

local PRESET_VALUES = {
    standard = { headDmgMult = 1.75, slotArReduction = 15, headProcChance = 15, armProcChance = 20, legProcChance = 25, damageDecay = 0.65, sweetSpotScale = 1.0 },
    brutal   = { headDmgMult = 2.35, slotArReduction = 10, headProcChance = 28, armProcChance = 30, legProcChance = 35, damageDecay = 0.78, sweetSpotScale = 1.35 },
    tactical = { headDmgMult = 1.60, slotArReduction = 28, headProcChance = 12, armProcChance = 25, legProcChance = 30, damageDecay = 0.55, sweetSpotScale = 1.15 },
    arcade   = { headDmgMult = 2.00, slotArReduction = 8,  headProcChance = 22, armProcChance = 25, legProcChance = 30, damageDecay = 0.85, sweetSpotScale = 1.50 },
}

local genSec    = storage.playerSection('SettingsBodyWeakpointsGeneral')
local procSec   = storage.playerSection('SettingsBodyWeakpointsProcs')
local debuffSec = storage.playerSection('SettingsBodyWeakpointsDebuffs')
local cleaveSec = storage.playerSection('SettingsWeaponCleave')

genSec:subscribe(require('openmw.async'):callback(function(_, key)
    if key ~= 'combatPreset' then return end
    local p = PRESET_VALUES[genSec:get('combatPreset') or 'standard']
    if not p then return end
    debuffSec:set('headDmgMult', p.headDmgMult)
    procSec:set('slotArReduction', p.slotArReduction)
    procSec:set('headProcChance', p.headProcChance)
    procSec:set('armProcChance', p.armProcChance)
    procSec:set('legProcChance', p.legProcChance)
    cleaveSec:set('damageDecay', p.damageDecay)
    cleaveSec:set('sweetSpotScale', p.sweetSpotScale)
end))
