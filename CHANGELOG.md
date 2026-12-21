## v1.9.0
- Replaced flat headshot concussion RNG with a 10% base proc chance plus a heavy-hit and cumulative head-trauma threshold.
- Added Block skill and helmet armor-rating concussion mitigation, capped at 95% reduction so headshots always retain at least a 5% risk floor.
- Updated concussions into a two-stage injury: brief full blindness on impact transitioning into a persistent 40% partial blindness until healed, rested, or cleansed at a shrine.
- Added subtle swing commitment that suppresses sprinting strictly during active melee swing wind-up, release, and weapon-draw/sheathe stance transitions without locking walking or strafing.
- Added fatigue-gated sprint lockout and +15% swing recovery drag when Fatigue drops below 15% until stamina recovers above 20%.
- Added late-arc grazing falloff (75% damage and stagger in the final 25% of a swing window) and automatic tight vertical chop cones when pitching upward or downward to prevent wall clanks in narrow spaces.
## v1.8.6
- Fixed an undefined getNearestPlayer() error in scripts/BodyWeakpoints/npc.lua when disarmed NPCs switched to hand-to-hand combat, stopping per-frame openmw.log error spam.
- Isolated magic hits in BodyWeakpoints so zero-damage/utility/scripted spells from magic mods are ignored and damaging spells only apply single-pass headshot multipliers without triggering physical armor dents, disarms, or shield-bypass damage.

## v1.8.5
- Fixed permanent Speed attribute loss if saving/reloading while holding a heavy weapon, under swing drag, or leg-rooted, or when toggling weapon burden off.
- Removed duplicate per-frame maintenance calls in weaponcleave/player.lua.
- Added humanoid actor safety guards to arrow deflection equipment checks and disarmed weapon recovery so non-humanoid creatures never trigger equipment slot errors.
- Cleaned up duplicate entries and non-ASCII characters in CHANGELOG.md.

## v2.0.5
- Fixed Ordinators and other shield-bearing guards being treated as backline healers, which made them constantly draw and sheathe their weapons while running around the player.
- Stopped shield-equipped melee NPCs from backpedaling or strafing sideways once inside melee range.

## - 2026-12-20
### Fixed
- Scaled arm-hit disarm chance by attacker vs. defender level, Strength, and Agility (3%-36%) so higher-level enemies resist being disarmed easily.
- Disarmed NPCs now actively recover and re-equip their dropped weapon after a brief stagger window, equip backup melee weapons, or switch immediately to Hand-to-Hand combat and throw punches instead of circling.
- Prevented hybrid bandits/enemies without a castable offensive spell or sufficient magicka from getting stuck in spellcasting stance while running around.

## v1.7.3
- **Claymore Swing Freeze & OpenMW 0.51 Spell Record Fix:** Fixed an invalid spell record lookup (invalid map<K, T> key) when applying swing drag, weapon weight burden, and limb debuffs, and removed corrupted header prefixes and UTF-8 BOM bytes introduced in v1.7.2.
## v1.7.2
- **Mid-Air Arrow Slicing & Unarmed Catching:** Releasing a melee swing right as an incoming arrow, bolt, or thrown weapon reaches you deflects it out of mid-air with steel clash sparks and audio, while timing an unarmed Hand-to-Hand strike snatches the projectile directly into your inventory.
- **Weapon Skill, Agility & Fatigue Deflection Rolls:** Deflection success scales with your active melee weapon skill, Agility, and current fatigue, with a configurable 20% chance for splintered shrapnel to graze you for half damage.
- **MCM Controls:** Added *6. Mid-Air Arrow Slicing & Catching* under *Options -> Scripts -> Precision & Momentum* to configure the swing window, skill roll toggle, shrapnel graze chance, unarmed catching, and fatigue cost.
## v1.7.1
- **NPC Squad AI & Spear Shield-Check Stability Fix:** Closed a missing block end in BodyWeakpoints/npc.lua squad healer/caster detection, deduplicated PM_ReceiveGroupHeal, and defined getEquippedShieldAR() for spear armor-piercing checks against shield-bearing NPCs.
## v1.7.0
- **Mid-Swing Feint / Cancel via Ready Weapon:** Pressing Ready Weapon during a windup or the opening frames of a swing cleanly aborts the attack for 6 fatigue, letting you cancel swings before hitting walls or allies without extra keybinds.
- **Airborne, High-Ground & Vertical Look-Pitch Strikes:** Attacking while airborne (+22% damage, +12 fatigue shock) or from higher elevation (+15% damage, +7 fatigue shock) adds downward momentum, while looking upward or downward dynamically biases 3D hit detection toward the target's head or legs.
- **Directional Footwork Leverage (Forward Step-In & Backpedal):** Stepping forward into a swing adds +12% impact damage and +8 fatigue shock, while swinging while retreating reduces leverage by 10%.
- **Combo Rhythm Cadence & Rotational Swing Torque:** Chaining follow-up swings within 0.15s-0.65s after a swing finishes grants +10% rhythm damage and +6 poise shock, and sweeping your camera horizontally into a swing adds up to +15% rotational torque bonus.
- **Sweet-Spot Follow-Through & Shield-Block Batter:** Clean outer sweet-spot hits preserve +15% extra cleave carry-through, and heavy blows against raised shields transfer blunt stamina shock and knockback to the blocker.
- **Counter-Swing Interrupts & Guard-Crushed Disarms:** Striking an enemy mid-windup interrupts their attack and staggers them, while hitting the arm of a stamina-depleted opponent deterministically disarms them with lateral weapon scatter and metallic clatter.
- **Squad Shield-Wall, Line-Replacement, Backline Caster & Healer AI:** Shield-bearing frontliners form a semi-circle shield wall to box the player in and slide into open gaps when allies fall, rogues circle-strafe toward your rear backstab cone, healers hang back behind the shield line to pulse group heals for injured teammates, and offensive casters hold behind the wall to select and channel offensive spells while they have magicka.
- **MCM Controls & Stability Fixes:** Added toggles under *5. Kinetic Systems & Spacing* for Ready Weapon Swing Feints and Plunging & Directional Footwork Momentum, and hoisted NPC state locals for clean initialization.
## v1.6.4
- Added compatibility with Patient Defense so dodged attacks are skipped by body weakpoint, armor denting, and kinetic damage rules for both players and NPCs.
- Routed secondary NPC cleave hits through OpenMW's standard hit pipeline when Patient Defense is active so manual dodges properly evade cleave swings.
- Removed unused helper functions from the BodyWeakpoints scripts to keep the codebase lean.
# Changelog - Precision And Momentum - True 3D Combat Overhaul (OpenMW)

## v1.6.0 - Dark & Darker Kinetic Systems, Spacing Physics & Full MCM Overhaul
- **Crossed Swings (Active Blade Clashes):** Simultaneous opposing melee swings clash mid-arc with directional sparks, metallic ring audio, and mutual recoil.
- **Momentum Chains & Poise System:** Consecutive clean hits build kinetic momentum stacks (momentumDmgPct per stack) and break enemy poise thresholds.
- **Point-Blank Handle Shoves & Wall-Pin Crushing:** Striking inside a long weapon's sweet-spot reach (handleCutoffUnits) lands as a haft shove that knocks enemies back and crushes them against walls.
- **1H Sidestep Slip-Counters:** Lateral sidesteps against incoming swings open a timed 1H riposte counter window.
- **Dark & Darker Shield Rim Bypasses & Shield-on-Back:** Precision angles around shield rims bypass blocks, while stowed shields passively deflect rear hits.
- **True Limb Trauma, Armor Denting & Helmet HS Reduction:** Repeated impacts dent individual armor pieces (Helmet, Cuirass, Left/Right Pauldrons & Gauntlets, Greaves, Boots), while helmets mitigate headshot multipliers.
- **Smarter Spacing/Falter AI & Ally-Safe Cleaves:** NPCs manage weapon reach spacing, falter on poise breaks, react to spell knockback, and friendly companions/guards are protected from accidental secondary cleave arcs.
- **Hit-Reaction Sparks, Impact Foley & 25ms Micro-Hitstop:** Layered directional impact sparks, metallic/flesh audio, and optional micro-hitstop on heavy impacts.
- **Full MCM Settings Coverage (Options -> Scripts -> Precision & Momentum):** Exposed all 47 kinetic, armor, concussion, rate-limiting, footwork, and one-click reset controls with tooltip descriptions and preset scaling.
# Changelog - Precision And Momentum - True 3D Combat Overhaul (OpenMW)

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

