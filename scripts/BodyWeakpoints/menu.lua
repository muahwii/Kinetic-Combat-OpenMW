local I = require('openmw.interfaces')
local storage = require('openmw.storage')

I.Settings.registerPage({
    key = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = 'Precision & Momentum',
    description = 'Unified kinetic combat overhaul: active weapon cleave, Dark & Darker spacing/shield physics, 3D hit zones, and reactive enemy AI.',
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsGeneral',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = '1. Core & Combat Presets',
    permanentStorage = true,
    settings = {
        { key = 'masterModEnabled', renderer = 'checkbox', name = 'Enable Precision & Momentum (Master Switch)', description = 'Master toggle to enable or disable the entire mod mid-session without uninstalling.', default = true },
        { key = 'combatPreset', renderer = 'select', name = 'Combat Feel Preset', description = 'One-click tuning profile across damage, armor mitigation, proc rates, and kinetic mechanics.', default = 'standard', argument = { l10n = 'PrecisionAndMomentum', items = { 'standard', 'brutal', 'tactical', 'arcade' } } },
        { key = 'enabled', renderer = 'checkbox', name = 'Enable 3D Hitboxes & Weakpoints', description = 'Enables deterministic 3D ray-to-mesh surface hit-zone resolution for head, torso, arms, and legs.', default = true },
        { key = 'showMessages', renderer = 'checkbox', name = 'Show Combat Messages', description = 'Displays on-screen HUD messages for weakpoint hits, parries, concussions, and limb procs.', default = false },
        { key = 'shieldRaiseKey', renderer = 'inputBinding', name = 'Active Shield Raise Key (Oblivion Guard)', description = 'Hold to physically raise and hold your equipped shield up in guard stance (default: V).', default = 'V', argument = { key = 'shieldRaiseKey', type = 'trigger' } },
        { key = 'footworkExposureEnabled', renderer = 'checkbox', name = 'Directional Footwork & Flank Shock', description = 'Applies fatigue disruption when struck while backpedaling (+10) or flanked from behind (+14).', default = true },
        { key = 'assassinBackstabEnabled', renderer = 'checkbox', name = 'Rogue & Creature Rear Backstab (2.0x)', description = 'Allows 1H bladed rogues and weapon-wielding creatures to deal 2.0x backstab damage during rear exposure.', default = true },
    },
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsProcs',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = '2. Hit Zones, Armor & Rate Limiting',
    permanentStorage = true,
    settings = {
        { key = 'slotArReduction', renderer = 'number', name = 'Slot AR Damage Reduction (%)', description = 'Percentage of struck armor slot rating converted into localized damage mitigation.', default = 15, argument = { integer = true, min = 0, max = 100 } },
        { key = 'slotArBlockMax', renderer = 'number', name = 'Max Armor Slot Deflection Chance (%)', description = 'Upper cap on how often heavy armor on a struck limb can deflect a localized status proc.', default = 75, argument = { integer = true, min = 0, max = 100 } },
        { key = 'headProcChance', renderer = 'number', name = 'Headshot Concussion Chance (%)', description = 'Base chance for unblocked head hits to trigger concussion blur and brief stagger.', default = 10, argument = { integer = true, min = 0, max = 100 } },
        { key = 'armProcChance', renderer = 'number', name = 'Arm Hit Disarm Chance (%)', description = 'Base chance for unblocked arm hits to knock a wielded weapon loose.', default = 20, argument = { integer = true, min = 0, max = 100 } },
        { key = 'legProcChance', renderer = 'number', name = 'Leg Hit Burden Chance (%)', description = 'Base chance for unblocked leg hits to apply a temporary heavy burden hobble.', default = 25, argument = { integer = true, min = 0, max = 100 } },
        { key = 'procCooldown', renderer = 'number', name = 'Per-Target Proc Cooldown (s)', description = 'Minimum seconds before the same target can suffer another localized limb proc.', default = 4.0, argument = { min = 0.0, max = 30.0 } },
        { key = 'maxProcsPerMin', renderer = 'number', name = 'Max Localized Procs Per Minute', description = 'Global rate limiter preventing status-effect spam in large multi-enemy brawls.', default = 12, argument = { integer = true, min = 1, max = 60 } },
    },
})

I.Settings.registerGroup({
    key = 'SettingsBodyWeakpointsDebuffs',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = '3. Zone Multipliers & Concussion Tuning',
    permanentStorage = true,
    settings = {
        { key = 'headDmgMult', renderer = 'number', name = 'Headshot Damage Multiplier', description = 'Damage multiplier applied on direct head impacts.', default = 1.75, argument = { min = 1.0, max = 5.0 } },
        { key = 'armDmgMult', renderer = 'number', name = 'Arm Hit Damage Multiplier', description = 'Damage multiplier applied on left or right arm impacts.', default = 0.85, argument = { min = 0.25, max = 2.0 } },
        { key = 'legDmgMult', renderer = 'number', name = 'Leg Hit Damage Multiplier', description = 'Damage multiplier applied on leg impacts.', default = 1.0, argument = { min = 0.25, max = 2.0 } },
        { key = 'headIntPenalty', renderer = 'number', name = 'Concussion Intelligence Drain', description = 'Temporary Intelligence reduction applied during a headshot concussion.', default = 15, argument = { integer = true, min = 0, max = 100 } },
        { key = 'headDuration', renderer = 'number', name = 'Concussion Duration (s)', description = 'Duration in seconds of headshot concussion vision blur and stat drain.', default = 2.5, argument = { min = 1.0, max = 20.0 } },
        { key = 'headBlindAlpha', renderer = 'number', name = 'Concussion Vision Blur Opacity', description = 'Screen vignette opacity (0.0 to 1.0) during a headshot concussion.', default = 0.55, argument = { min = 0.0, max = 1.0 } },
        { key = 'headSwingLockout', renderer = 'number', name = 'Concussion Headshot Lockout (Swings)', description = 'Number of consecutive hits blocked from triggering another headshot right after a head blow.', default = 2, argument = { integer = true, min = 0, max = 10 } },
    },
})

local PRESET_VALUES = {
    standard = { headDmgMult = 1.75, slotArReduction = 15, headProcChance = 10, armProcChance = 20, legProcChance = 25, damageDecay = 0.65, sweetSpotScale = 1.0, momentumDmgPct = 4.5 },
    brutal   = { headDmgMult = 2.35, slotArReduction = 10, headProcChance = 28, armProcChance = 30, legProcChance = 35, damageDecay = 0.78, sweetSpotScale = 1.35, momentumDmgPct = 6.5 },
    tactical = { headDmgMult = 1.60, slotArReduction = 28, headProcChance = 12, armProcChance = 25, legProcChance = 30, damageDecay = 0.55, sweetSpotScale = 1.15, momentumDmgPct = 4.0 },
    arcade   = { headDmgMult = 2.00, slotArReduction = 8,  headProcChance = 22, armProcChance = 25, legProcChance = 30, damageDecay = 0.85, sweetSpotScale = 1.50, momentumDmgPct = 7.5 },
}

local genSec    = storage.playerSection('SettingsBodyWeakpointsGeneral')
local procSec   = storage.playerSection('SettingsBodyWeakpointsProcs')
local debuffSec = storage.playerSection('SettingsBodyWeakpointsDebuffs')
local cleaveSec = storage.playerSection('SettingsWeaponCleave')
local betaSec   = storage.playerSection('SettingsKineticBeta')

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
    betaSec:set('momentumDmgPct', p.momentumDmgPct)
end))
