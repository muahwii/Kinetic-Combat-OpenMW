# Changelog - Precision and Momentum: Kinetic Combat

## v1.5.0 - Kinetic Physics, 3D Impact Localization & Footwork Update
- **Exact 3D Ray-to-Mesh & Ray-AABB Surface Impact Localization:** Melee and ranged hits resolve exact 3D surface impact points on both players and enemies, eliminating arbitrary zone rolls and evaluating individual Left vs. Right Pauldron and Gauntlet armor independently.
- **3D Bounding-Box & Aim-Pitch Hitboxes (All Enemy Types):** Both two-handed sweeps and one-handed cleaves use surface-radius distance and camera-pitch blade elevation across all NPCs and creatures (humanoids, wide beasts/constructs, low crawlers, and airborne targets).
- **1-Handed vs. 2-Handed Cleave Balance:** Tightened one-handed secondary cleave reach (`102` units), forward cone (`~94 deg`), cooldown (`1.35x`), and carry-over (`38%`, or `~28%` when holding a shield) so two-handed weapons clearly lead in reach, arc width, sweet-spot power, and crowd cleaves.
- **Wall & Stone Impact Hand-Sting Recoil:** Striking solid walls, doors, or floors mid-swing stops the cleave arc, plays a metallic/stone impact ring, applies a smooth quadratic ease-out camera shock, and drains fatigue scaled by weapon weight vs. Strength (with clutter-safe filtering so lightweight tabletop items never trigger false wall-clanks).
- **Symmetric NPC Wall-Clank Deflection & Heavy Over-Swing Whiff Recovery:** Enemy NPCs swinging two-handed weapons in narrow doorways or corridors also deflect off solid stone geometry, while charged two-handed whiffs carry follow-through recovery scaled by weapon weight, Strength, and Agility.
- **Directional Footwork Exposure & Rogue/Creature Rear Backstab (`2x` Damage):** Backpedaling while struck (`+10` fatigue shock) and flank/rear hits (`+14` fatigue shock) disrupt footing symmetrically for players and NPCs. Thief/Assassin/Rogue NPCs with 1-handed weapons and weapon-wielding creatures (Dremora, Skeletons, Golden Saints, Rieklings, Goblins, etc.) wielding 1-handed bladed weapons (`Short Blade`, `Long Blade`, `1H Axe`) deal `2.0x` backstab damage (`Backstabbed!`) during a `1.0s` rear exposure window.
- **Low-Fatigue Form Breakdown (`<25%` Stamina):** Below 25% stamina, sweet-spot precision bonuses taper off and hand-sting recoil increases for both players and NPCs until recovering breath.
- **MCM Controls & Compatibility:** Added toggles and intensity scaling across *General & Rate Limiting* and *Two-Handed Swing & Shield Settings*, verified with zero VFS overrides, zero `I.*` interface collisions, and clean stacking alongside *N'Garde - Active Block and Parry*.

## v1.4.0
- Added 1-click Combat Feel Preset selector (Standard, Brutal / Lethal, Tactical / Heavy Armor, Arcade / Cleave-Heavy) under Options -> Scripts -> Precision & Momentum.
- Unified l10n = 'PrecisionAndMomentum' across BodyWeakpoints and WeaponCleave settings menus to eliminate missing-locale warnings in openmw.log.
- Cleaned up README.txt encoding and updated release documentation.

## v1.3.1
- Added I.OpenMWNative optional bridge hooks (getMouseVelocity kinetic flick banner, controller rumble, shockwave physics impulses, and frame profiler markers).
- Refined weapon-type sweet spots, heavy weapon STR/Speed recovery curves, and shield recoil behavior.
