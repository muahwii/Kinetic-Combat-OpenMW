# Precision And Momentum - True 3D Combat Overhaul (OpenMW) (v1.8.3)

**Dark & Darker-inspired physical melee overhaul for OpenMW 0.49, 0.50, and 0.51+.**

Precision and Momentum replaces Morrowind's static point-and-click combat with deliberate, weighty melee physics where weapon reach, spacing, footwork, and armor pieces actually matterÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Âwhile keeping your Morrowind skills, fatigue, and RPG progression at the center of every fight.

## Core Combat Systems (v1.8.3)
- **3D Weapon Arcs & Ray-to-Mesh Hitboxes:** Swings trace real 3D weapon arcs and bounding-box/mesh surface hit zones (Head, Torso, Left/Right Arm, Legs) across humanoids, beasts, crawlers, and airborne creatures.
- **Crossed Swings (Active Blade Clashes):** Opposing swings colliding mid-arc clash with sparks, metallic audio, and recoil.
- **Momentum Chains & Poise Breaks:** Consecutive clean hits build kinetic momentum damage stacks and stagger enemies when their poise breaks.
- **Point-Blank Handle Shoves & Wall-Pin Crushing:** Inside a long weapon's minimum reach (handleCutoffUnits), attacks land as haft shoves that knock foes back and crush them against walls.
- **1H Sidestep Slip-Counters:** Sidestepping incoming attacks with a one-handed weapon opens a timed riposte window.
- **Dark & Darker Shield Rim Bypasses & Shield-on-Back:** Angled strikes can skim past shield rims, and shields carried on your back passively deflect rear blows.
- **True Limb Trauma, Armor Denting & Localized Procs:** Individual armor pieces dent under repeated blows, helmets mitigate headshot damage, and unblocked hits can trigger concussion blur, arm disarm, or leg burden.
- **Directional Footwork & Rear Backstab (2.0x):** Backpedaling or getting flanked drains footing, and 1H rogues / weapon-wielding creatures deal 2.0x backstab damage during rear exposure.
- **Wall-Clank Recoil & Low-Fatigue Form Breakdown:** Hitting stone walls mid-swing rings your weapon and drains fatigue, and fighting below 25% stamina degrades precision.
- **Smarter Spacing AI & Ally-Safe Cleaves:** Enemies respect weapon reach and falter on poise breaks, while companions and guards are protected from accidental secondary cleaves.

## In-Game Configuration (MCM)
Open **Options -> Scripts -> Precision & Momentum** anytime in-game to choose a 1-click **Combat Feel Preset** (Standard, Brutal / Lethal, Tactical / Heavy Armor, Arcade / Cleave-Heavy) or fine-tune all 47 individual settings across 5 sections, including a one-click **Reset Active Trauma, Dents & Momentum** toggle.

## Installation
1. Extract **Precision And Momentum - True 3D Combat Overhaul (OpenMW)** into your OpenMW mods folder (or install via Mod Organizer 2).
2. Enable **PrecisionAndMomentum.omwscripts** in your load order.
3. *(Optional)* Pair with **[OpenMW_NativeLoader (CSSE)](https://github.com/muahwii/OpenMW_NativeLoader-CSSE)** for XInput controller rumble and native hitstop pacing.
