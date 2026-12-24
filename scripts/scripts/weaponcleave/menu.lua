local I = require('openmw.interfaces')

I.Settings.registerGroup({
    key = 'SettingsWeaponCleave',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = '4. Weapon Cleave & Sweet Spots',
    permanentStorage = true,
    settings = {
        { key = 'enabled', renderer = 'checkbox', name = 'Enable Active Weapon Cleave', default = true },
        { key = 'sweetSpotsEnabled', renderer = 'checkbox', name = 'Enable Weapon Sweet Spots & Mid-Shaft Sour-Spots', default = true },
        { key = 'shieldStopsCleave', renderer = 'checkbox', name = 'Square Shield Blocks Stop Cleave', default = true },
        { key = 'wallClankRecoil', renderer = 'checkbox', name = 'Wall & Stone Impact Hand-Sting', default = true },
        { key = 'allowWhiffDrag', renderer = 'checkbox', name = 'Enable Whiff Swing-Drag Hit Detection', description = 'Allows dragged melee swings that begin in empty air to connect mid-arc.', default = true },
        { key = 'heavyWhiffPenalty', renderer = 'checkbox', name = '2H Heavy Whiff Recoil & Follow-Through Audio', description = 'Applies follow-through recoil, recovery delay, and whoosh/fatigue audio when missing heavy two-handed swings.', default = true },
        { key = 'nonLethalSecondary', renderer = 'checkbox', name = 'Non-Lethal Secondary Cleave Targets', default = true },
        { key = 'swingWindow', renderer = 'number', name = 'Active Swing Drag Window (Seconds)', default = 0.40, argument = { min = 0.15, max = 1.00 } },
        { key = 'bladeArcCos', renderer = 'number', name = 'Blade Width (Cosine: Higher = Tighter)', default = 0.88, argument = { min = 0.30, max = 0.98 } },
        { key = 'damageDecay', renderer = 'number', name = 'Cleave Damage Carry-Through (0.65 = 65%)', default = 0.65, argument = { min = 0.10, max = 1.00 } },
        { key = 'sweetSpotScale', renderer = 'number', name = 'Sweet Spot & Armor Crush Scale', default = 1.0, argument = { min = 0.0, max = 2.5 } },
    },
})

I.Settings.registerGroup({
    key = 'SettingsKineticBeta',
    page = 'PrecisionAndMomentumPage',
    l10n = 'PrecisionAndMomentum',
    name = '5. v1.6.0: Kinetic Systems & Spacing',
    permanentStorage = true,
    settings = {
        { key = 'enableBladeClash', renderer = 'checkbox', name = 'Crossed Swings (Active Blade Clashes)', description = 'Simultaneous opposing melee swings clash mid-arc with sparks, metallic ring, and recoil.', default = true },
        { key = 'enableMomentumPoise', renderer = 'checkbox', name = 'Momentum Chains & Poise System', description = 'Consecutive clean hits build kinetic momentum stacks and break enemy poise thresholds.', default = true },
        { key = 'enableHandleStrikes', renderer = 'checkbox', name = 'Point-Blank Handle Shoves & Wall-Pin Crushing', description = 'Inside long-weapon minimum reach, strikes land as haft shoves that knock foes back and crush against walls.', default = true },
        { key = 'enableSlipCounter1H', renderer = 'checkbox', name = '1H Sidestep Slip-Counters', description = 'Lateral sidesteps against incoming swings grant a brief 1H riposte counter window.', default = true },
        { key = 'enableShieldRimSkim', renderer = 'checkbox', name = 'Dark & Darker Shield Rim Bypasses & Shield-on-Back', description = 'Precision angles around shield rims bypass blocks, and stowed shields passively deflect rear blows.', default = true },
        { key = 'enableLimbTrauma', renderer = 'checkbox', name = 'True Limb Trauma, Armor Denting & Helmet HS Reduction', description = 'Repeated hits dent specific armor pieces while helmets mitigate headshot multipliers.', default = true },
        { key = 'enableAllySafeCleave', renderer = 'checkbox', name = 'In-Combat Companion & Guard Cleave Guard', description = 'Prevents secondary cleave arcs from accidentally hitting friendly companions or town guards.', default = true },
        { key = 'enableHitSparks', renderer = 'checkbox', name = 'Hit-Reaction Sparks & Impact Audio', description = 'Spawns directional metallic sparks and layered foley audio on armor, shield, and blade impacts.', default = true },
        { key = 'enableHitstop', renderer = 'checkbox', name = 'Micro-Hitstop on Heavy Impacts (18ms)', description = 'Adds subtle 18ms impact slow-frames on heavy kinetic blows when enabled.', default = false },
        { key = 'enableSwingFeints', renderer = 'checkbox', name = 'Mid-Swing Feints via Ready Weapon', description = 'Pressing Ready Weapon during a windup or opening swing frames cleanly aborts the attack for 6 fatigue.', default = true },
        { key = 'enablePlungeAndLunge', renderer = 'checkbox', name = 'Plunging & Directional Footwork Momentum', description = 'Airborne/high-ground plunging strikes and forward step-in swings gain momentum, while retreating swings lose leverage.', default = true },
        { key = 'handleCutoffUnits', renderer = 'number', name = 'Long-Weapon Handle Cutoff (Units)', description = 'Minimum distance in units below which long weapons deliver point-blank haft shoves instead of full blade arcs.', default = 48, argument = { integer = true, min = 25, max = 75 } },
        { key = 'momentumDmgPct', renderer = 'number', name = 'Momentum Damage Bonus Per Stack (%)', description = 'Bonus damage percentage gained per active kinetic momentum stack.', default = 4.5, argument = { min = 0.0, max = 15.0 } },
        { key = 'enableDevHitCoords', renderer = 'checkbox', name = 'Dev Mode: Exact 3D Hit Coordinates Overlay (or press F8)', description = 'Displays exact 3D hit coordinates (X, Y, Z), capsule height %, weapon segment, and resolved weakpoint zone on-screen and in openmw.log.', default = false },
        { key = 'resetKineticState', renderer = 'checkbox', name = 'Reset Active Trauma, Dents & Momentum (One-Click)', description = 'Immediately clears all active limb trauma, armor dents, and momentum stacks on your character.', default = false },
    },
})
I.Settings.registerGroup({ key = 'SettingsArrowDeflect', page = 'PrecisionAndMomentumPage', l10n = 'PrecisionAndMomentum', name = '6. Mid-Air Arrow Slicing & Catching', permanentStorage = true, settings = { { key = 'enabled', renderer = 'checkbox', name = 'Enable Mid-Air Arrow Slicing & Catching', default = true }, { key = 'deflectWindow', renderer = 'number', name = 'Swing Deflect Window (Seconds)', default = 0.25, argument = { min = 0.10, max = 0.60 } }, { key = 'useSkillRoll', renderer = 'checkbox', name = 'Use Weapon Skill & Agility Roll', default = true }, { key = 'shrapnelChance', renderer = 'number', name = 'Shrapnel Graze Chance (%)', default = 20, argument = { integer = true, min = 0, max = 100 } }, { key = 'catchUnarmed', renderer = 'checkbox', name = 'Allow Unarmed Arrow Catching', default = true }, { key = 'fatigueCost', renderer = 'number', name = 'Fatigue Cost per Deflect', default = 5, argument = { integer = true, min = 0, max = 25 } } } })
