local I = require('openmw.interfaces')

I.Settings.registerPage({
    key = 'PrecisionAndMomentumPage',
    l10n = 'BodyWeakpoints',
    name = 'Precision & Momentum',
    description = 'Unified kinetic combat overhaul: active weapon cleave, weapon-class armor physics, directional shield blocking, and compact 3D hit zones.',
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsGeneral',
    page = 'PrecisionAndMomentumPage',
    l10n = 'BodyWeakpoints',
    name = 'General & Rate Limiting',
    permanentStorage = true,
    settings = {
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
    l10n = 'BodyWeakpoints',
    name = 'Proc Chances & Armor Mitigation',
    permanentStorage = true,
    settings = {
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
    l10n = 'BodyWeakpoints',
    name = 'Weakpoint Debuff Values',
    permanentStorage = true,
    settings = {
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
