================================================================================
  PRECISION AND MOMENTUM: KINETIC COMBAT
  OpenMW Lua Combat Overhaul (0.49 / 0.50 / 0.51+)
  Version 1.3.1
================================================================================

OVERVIEW
--------
Precision and Momentum: Kinetic Combat overhauls Morrowind's melee and ranged
contact model in OpenMW Lua by coupling spatial hit-zone resolution with
momentum-based cleave physics, directional shield geometry, and asymmetrical
weapon-class armor interactions.

Rather than relying on flat RNG rolls for hit locations or blanket stat bloat,
the framework evaluates 3D contact coordinates, bounding-box proportions,
actor yaw/pitch vectors, and weapon wind-up durations at the moment of impact.

CORE ARCHITECTURE
-----------------
Both subsystems operate under a unified OpenMW script registration and share
a single configuration page under Options -> Scripts -> Precision & Momentum:

  1. Spatial Hit-Zone & Slot Mitigation Engine (BodyWeakpoints)
     * Evaluates 3D impact coordinates (`hitPos`) against live actor bounding
       boxes (`getBoundingBox().halfSize`), dynamically scaling zone ratios
       between bipedal humanoids and low-profile/quadruped creatures.
     * Falls back to attacker eye-height and look-pitch ray projection when
       contact coordinates are omitted, eliminating arbitrary melee zone RNG.
     * Resolves armor rating per struck equipment slot (`Helmet`, `Cuirass`,
       `Pauldrons/Gauntlets`, `Greaves/Boots`) and handles localized status
       procs (concussion, disarm, leg burden) with rate-limiting buffers.

  2. Momentum Cleave & Directional Shield Physics (WeaponCleave)
     * Two-Handed Drag Cleave: Tracks angular camera sweep (`yaw` delta) across
       an active swing window, carrying momentum into secondary targets with
       weight-scaled damage decay, fatigue cost, and follow-through drag.
     * One-Handed Frontal Cleave: Non-dagger 1H weapons project an immediate
       frontal-arc splash on impact (default 125-unit reach, 2-target cap,
       55% carry-over) without requiring post-swing camera drag.
     * Directional Left-Side Shield Hitbox: Projects contact offsets onto the
       defender's `CarriedLeft` lateral vector and torso/arm height envelope.
       Strikes aimed at the weapon arm, head, or legs bypass the shield, while
       direct shield hits respect a 2.5s block cooldown and 2H shield-crush
       thresholds.

WEAPON-CLASS ARMOR & FATIGUE PROFILES (Symmetrical: Player & NPCs)
--------------------------------------------------------------------
  * Melee Piercing (Spears & Charged Daggers)
    - 55% per-swing probability (configurable) to bypass slot armor mitigation
      completely.
    - Daggers never cleave and enforce a >= 0.40s minimum wind-up hold before
      triggering armor-ignore penetration; rapid tap-spamming does not proc.
  * Ranged Projectiles (Bows, Crossbows, Thrown)
    - Consistent 35% armor penetration on impact, separated from melee
      armor-ignore rolls.
  * Blunt Weapons (1H Maces/Clubs, Staves, 2H Warhammers)
    - Deals blunt trauma penetration directly through armor (22% on 1H Blunt,
      18% on Staves, 35% STR/Blunt-scaled on 2H Warhammers) alongside direct
      fatigue shock (+4 to +16) and 15% armor/shield condition degradation on
      1H Maces & Clubs.
  * Axes (1H War Axes & 2H Battle Axes)
    - Degrades equipped armor and shield condition on hit (15% per strike on
      1H Axes, 25% on 2H Battle Axes) paired with STR/Axe-scaled penetration.
  * NPC Symmetry & Survival Clamping
    - Hostile NPCs utilize the same weapon profiles and secondary cleave
      (2.0s cooldown, 50% decay), while all incoming NPC hits are clamped to a
      45% Max HP ceiling (configurable) to prevent single-hit deaths.

v1.1.0 CHANGELOG
----------------
  * Unified the settings interface into a single `Precision & Momentum` page
    under Options -> Scripts and bridged player settings to NPC/Creature
    contexts via shared global storage.
  * Replaced random melee contact weights with deterministic 3D bounding-box
    and aim-pitch projection across all humanoid and creature meshes.
  * Added directional `CarriedLeft` shield contact filtering, per-defender
    block cooldowns, and 2H/Spear shield-crush chip-through damage.
  * Implemented distinct armor-physics identities for Piercing (55% armor
    ignore + 0.40s dagger charge gate), Ranged (35% pen), Blunt (armor-crush
    penetration + fatigue shock), Axes (armor/shield durability chip), and
    1H frontal-arc cleave.
  * Moved the headshot concussion overlay onto OpenMW's `Scene` UI layer
    beneath `HUD` so health/magicka/fatigue bars and third-party HUD widgets
    remain unobstructed.
  * Added automatic runtime detection for N'Garde, yielding parry/block/riposte
    authority to N'Garde while preserving cleave and hit-zone physics.
  * Resolved Lua scope/syntax issues, cleaned UTF-8 HUD notifications, and
    stripped development backup files from the release archive.

COMPATIBILITY & LOAD ORDER
--------------------------
  * N'Garde:
    - Built-in runtime bridge. Place Precision and Momentum BELOW N'Garde in
      your load order so N'Garde resolves active parries first and Precision
      and Momentum processes cleave, hit zones, and survival caps on unparried
      hits.
  * HUD & UI Bar Mods:
    - Full compatibility out of the box via `Scene`-layer concussion rendering.
  * Transporter Lights - OpenMW (Optional Patch):
    - A standalone compatibility patch (`TransporterLights-OpenMW-StaleObjectFix-Patch.zip`)
      is available in Optional Files to guard `pickFallbackLight` and
      `selectLight` against invalidated/unloaded transporter references. Place
      below Transporter Lights.

CREDITS
-------
  * SlimEnemyBars by fasmods — for enemy health bar integration and UI layer
    compatibility.

INSTALLATION
------------
  1. Extract the archive into your OpenMW mods directory so that
     `PrecisionAndMomentum.omwscripts` and the `scripts/` folder sit at the
     mod root.
  2. Enable `PrecisionAndMomentum.omwscripts` in the OpenMW Launcher under
     Content Files -> Scripts (or add `content=PrecisionAndMomentum.omwscripts`
     to `openmw.cfg`).
