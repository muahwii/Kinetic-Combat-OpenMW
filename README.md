# Precision & Momentum: Kinetic Combat & Hitbox Overhaul (v1.1.0)

A pure OpenMW-Lua combat overhaul for **OpenMW 0.50 / 0.51+** (with optional **VR** and **OpenMW 0.49** builds) bringing deterministic 3D aimed hitboxes, multi-target cleaves, mid-swing momentum dragging, directional shield blocking, and symmetrical weapon-class armor/fatigue mechanics to both the player and NPCs.

## What's New in v1.1.0

### Added
* **Unified Settings Interface:** Merged `BodyWeakpoints` and `WeaponCleave` into a single **Precision & Momentum** page under `Options -> Scripts` with live global-storage synchronization across Player, NPC, and Creature contexts.
* **Weapon-Class Armor & Fatigue Profiles (Symmetrical: Player & NPCs):**
  * **Melee Piercing (Spears & Charged Daggers):** 55% per-swing probability (configurable) to bypass slot armor mitigation; daggers enforce a `>= 0.40s` minimum wind-up hold (configurable) and never cleave.
  * **Ranged Projectiles (Bows, Crossbows, Thrown):** Consistent 35% armor penetration on impact, separated from melee armor-ignore rolls.
  * **Blunt Weapons (1H Maces/Clubs, Staves, 2H Warhammers):** Blunt trauma armor penetration (`22%` on 1H Blunt, `18%` on Staves, `35%` STR/Blunt-scaled on 2H Warhammers) paired with direct fatigue shock (`+4` to `+16`) and `15%` armor/shield condition degradation on 1H Maces & Clubs.
  * **Axes (1H War Axes & 2H Battle Axes):** Degrades equipped armor and shield condition on hit (`15%` per strike on 1H Axes, `25%` on 2H Battle Axes) alongside STR/Axe-scaled armor penetration.
* **One-Handed Frontal-Arc Cleave:** Immediate frontal-arc splash on impact for non-dagger 1H melee weapons (`125`-unit reach, `2`-target cap, `55%` default damage carry-over).
* **Directional Shield Hitbox & Survival Clamping:** Physical `CarriedLeft` shield contact filtering, `2.5s` per-defender block cooldown, `70%` 2H/Spear shield-crush chip-through damage, and a `45%` Max HP per-hit survival cap on incoming NPC attacks.
* **N'Garde Compatibility:** Automatic runtime detection yielding parry/block/riposte authority to N'Garde while preserving cleave, hit-zone physics, and survival caps on unparried hits.
* **HUD & Slim Enemy Bars Compatibility:** Headshot concussion darkening renders on OpenMW's `Scene` UI layer beneath `HUD` so health/magicka/fatigue bars and third-party UI widgets stay unobstructed.

### Fixed
* Replaced random melee hit-zone weights with deterministic 3D bounding-box scaling and aim-pitch ray projection across humanoids and quadruped/low-profile creatures.
* Fixed Lua syntax/scope issues in `BodyWeakpoints/player.lua`, `weaponcleave/player.lua`, and `weaponcleave/actor.lua`.
* Cleaned double-encoded UTF-8 HUD notification strings in `BodyWeakpoints/npc.lua` and removed all development backup files from release packages.

## Quick Install
1. Download the `.zip` archive matching your OpenMW version (`0.50 / 0.51+`, `VR`, or `0.49`) from **Assets** below.
2. Install via **Mod Organizer 2** or extract into a mod folder and register in `openmw.cfg`.
3. Enable the `.omwscripts` entries in the OpenMW Launcher (or MO2) and customize values anytime under **Options -> Scripts -> Precision & Momentum**.

