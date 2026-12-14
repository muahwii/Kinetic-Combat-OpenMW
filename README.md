# Precision & Momentum: Kinetic Combat & Hitbox Overhaul (v1.5.3)

A pure OpenMW-Lua combat overhaul for **OpenMW 0.50 / 0.51+** (no ESP required) bringing deterministic 3D aimed hitboxes, multi-target 1H/2H cleaves, mid-swing momentum dragging, directional shield blocking, and symmetrical weapon-class armor/fatigue physics to both the player and NPCs.

## What's New in v1.5.3

### Fixed & Improved
- **Archetype-Aware 3D Weakpoint Hitboxes:** Targets are now classified dynamically by 3D bounding proportions—separating **Humanoids**, **Tall/Horned Daedra** (`Dremora`, `Golden Saint`), **Wide Hulks** (`Ogrim`, `Atronachs`), **Quadrupeds/Beasts** (`Guar`, `Clannfear`), and **Winged Flyers** (`Cliff Racer`) so headshots, wing/arm disarms, leg cripples, and torso hits align with each creature's real silhouette.
- **Headshot Concussion & Blind Fix:** Replaced stuck engine Blind effects with a clean timed HUD overlay (`headBlindAlpha`), properly tracked Intelligence/Agility concussion penalties (`appliedHeadIntDmg` / `appliedHeadAgiDmg`) so attributes always restore cleanly, and enforced `HEAD_SWING_LOCKOUT` against rapid chain-concussions.
- **PM 3D Hitbox Studio (`tools/PM_3DHitboxStudio`):** Added a local Three.js 3D weakpoint visualizer for inspecting and tuning directional hitbox zones across creature archetypes.

## What's New in v1.5.2

### Fixed & Improved
- **Spear Thrust & Follow-Up Registration (SpearTwoWide):** Removed premature swing aborts on single-target drag weapons so extended spear thrusts deliver their first hit cleanly, cleared lingering multi-target cleave windows on primary hits so follow-up pokes never lock out, and prioritized thrust damage in whiff-thrust calculations.
- **Synthetic Hit Combat AI & Mod Compatibility:** Enforced Combat AI targeting on primary extended hits above 20% HP so enemies stay aggroed while keeping MercyCAO, Surrender, and Knockout flee/surrender logic intact.
- **GRIP Stance Compatibility (Map::At Freeze Fix) & 1H Release Handling:** Prevented whiff-drag synthetic Combat.onHit calls from passing runtime-generated GRIP records (Generated:), wrapped Combat.onHit in a safe pcall health/fatigue fallback, and cleaned up 1H release handling.
- **N'Garde Compatibility:** Yielded P&M's timed parry window when N'Garde is active so parry and riposte mechanics never double-trigger.
- **Timed Parry & Riposte Wiring:** Connected WeaponCleave_Parried (-22 attacker fatigue) and WeaponCleave_GrantRiposte (1.6s +30% damage riposte window) across actor and player handlers.

### Previous Highlights (v1.2.0 Ã¢â‚¬â€œ v1.3.0)
- **Full Combat HUD Localization (l10n/PrecisionAndMomentum/en.yaml):** Migrated combat notifications to OpenMW core.l10n.
- **120 Hz C++ Shockwaves & QPC Profiling (OpenMW_NativeLoader SDK v12+):** Heavy cleaves (>= 18 DMG) and timed parries emit 120 Hz C++ physics shockwaves with sub-microsecond QPC profiling and standalone fallback.
- **Sub-Frame Swept 1H + 2H Blade Arc Interpolation:** Swept yaw interpolation (isInSweptArc) prevents fast camera flicks from tunneling past thin targets.

## Quick Install
1. Download PrecisionAndMomentum-KineticCombat-Hitbox-0.50-0.51-v1.5.3.zip from Releases (or Nexus Mods).
2. Extract and enable via **Mod Organizer 2** or add data=... and content=PrecisionAndMomentum.omwscripts near the bottom of openmw.cfg.
3. Customize any setting in-game under **Options -> Scripts -> Precision & Momentum**.