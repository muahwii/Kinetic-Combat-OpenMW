================================================================================
  PRECISION AND MOMENTUM: KINETIC COMBAT
  OpenMW Lua Combat Overhaul (0.49 / 0.50 / 0.51+)
  Version 1.5.1
================================================================================

OVERVIEW
--------
Precision and Momentum: Kinetic Combat overhauls Morrowind's melee and ranged
contact model in OpenMW Lua by coupling deterministic 3D surface hit-zone
resolution with momentum-based cleave physics, terrain impact feedback,
directional footwork exposure, and asymmetrical weapon-class armor rules.

CORE ARCHITECTURE
-----------------
Both subsystems operate under a unified OpenMW script registration and share
a single configuration page under Options -> Scripts -> Precision & Momentum:

  1. Exact 3D Ray-to-Mesh & Slot Mitigation Engine (BodyWeakpoints)
     * Resolves exact 3D impact points via `attack.hitPos`, live `nearby.castRay`
       mesh intersection, and 3D Ray-AABB bounding-box entry projection across
       all humanoid, beast, crawler, construct, and airborne creature meshes.
     * Evaluates armor rating per struck equipment slot (`Helmet`, `Cuirass`,
       individual `Left` vs. `Right Pauldron/Gauntlet`, `Greaves/Boots`) and
       handles localized status procs (concussion, disarm, leg burden) with
       rate-limiting buffers.
     * Directional Footwork & Rear Backstab (`2x` Damage): Backpedaling while
       struck (+10 fatigue shock) and flank/rear hits (+14 fatigue shock)
       disrupt footing symmetrically for players and NPCs. Thief/Assassin/Rogue
       NPCs with 1-handed weapons and weapon-wielding creatures (Dremora,
       Skeletons, Golden Saints, Rieklings, Goblins, etc.) wielding 1-handed
       bladed weapons (Short Blade, Long Blade, 1H Axe) deal 2.0x backstab
       damage ("Backstabbed!") during a 1.0s rear exposure window.

  2. Momentum Cleave, Terrain Recoil & 3D Hitbox Physics (WeaponCleave)
     * Two-Handed Drag Cleave: Tracks angular camera sweep (`yaw` delta) and
       3D bounding-box + aim-pitch intersection across an active swing window,
       carrying momentum into secondary targets with weight-scaled damage
       decay, fatigue cost, and follow-through drag.
     * One-Handed Close-Quarters Cleave: Non-dagger 1H weapons project a tight
       frontal grazing clip (102-unit reach, ~94-deg cone, 38% carry-over or
       ~28% when holding a shield) so two-handed weapons clearly lead in reach,
       arc width, sweet-spot power, and crowd cleaves.
     * Wall & Stone Impact Hand-Sting + Heavy Whiff Recovery: Striking solid
       walls, doors, or floors mid-swing stops the cleave arc with a metallic/
       stone impact ring, quadratic ease-out camera shock, and weight-vs-STR
       fatigue drain (symmetrical for NPCs), while lightweight tabletop clutter
       is ignored. Charged 2H whiffs carry follow-through recovery scaled by
       weapon weight, Strength, and Agility.
     * Low-Fatigue Form Breakdown (<25% Stamina): Below 25% stamina, sweet-spot
       precision bonuses taper off and hand-sting recoil increases for both
       players and NPCs until recovering breath.

WEAPON-CLASS ARMOR & FATIGUE PROFILES (Symmetrical: Player & NPCs)
--------------------------------------------------------------------
  * Melee Piercing (Spears & Charged Daggers)
    - High armor-ignore penetration; daggers never cleave and require a >= 0.40s
      minimum wind-up hold before triggering armor bypass.
  * Blunt Weapons (1H Maces/Clubs, Staves, 2H Warhammers)
    - Deals blunt trauma penetration directly through armor alongside fatigue
      shock and armor/shield condition degradation on 1H Maces & Clubs.
  * Axes (1H War Axes & 2H Battle Axes)
    - Degrades equipped armor and shield condition on hit paired with
      STR/Axe-scaled armor penetration.

COMPATIBILITY & LOAD ORDER
--------------------------
  * N'Garde - Active Block and Parry:
    - Built-in runtime detection yields active parry/riposte authority to
      N'Garde while keeping weapon cleave, terrain recoil, footwork exposure,
      and 3D hit-zone physics active. Place Precision and Momentum BELOW
      N'Garde in your load order.
  * HUD, Camera & Animation Mods:
    - Full compatibility out of the box via additive camera offsets and
      `Scene`-layer concussion rendering.

INSTALLATION
------------
  1. Extract the archive into your OpenMW mods directory so that
     `PrecisionAndMomentum.omwscripts` and the `scripts/` folder sit at the
     mod root.
  2. Enable `PrecisionAndMomentum.omwscripts` in the OpenMW Launcher under
     Content Files -> Scripts (or add `content=PrecisionAndMomentum.omwscripts`
     to `openmw.cfg`).
