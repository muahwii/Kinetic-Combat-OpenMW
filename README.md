# Precision & Momentum: True 3D Combat Overhaul (v2.0.4)

**For OpenMW 0.50 / 0.51 / 0.52+** *(100% pure Lua via `.omwscripts` with zero `.esp` edits ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â compatible out of the box with Tamriel Rebuilt, Project Cyrodiil, SHotN, and modded weapons/armor).*

## Core Systems
- **5-Ray 3D Blade-Fan & Center-Crosshair Ray Hitboxes:** Swings trace directly along your center-screen camera ray and oriented diagonal/vertical 3D swing planes (`-89Ãƒâ€šÃ‚Â°` overhead to `+89Ãƒâ€šÃ‚Â°` underfoot) with world-geometry collision checks, multi-target cleave carry-through, late-arc grazing falloff, and indoor horizontal wall clanks that reward vertical chops and thrusts.
- **Archetype-Calibrated 3D Mob & Equipment Hitboxes:** Tailored 3D hitbox proportions for bipedal humanoids (`16 x 64` + equipment bulk), giants/constructs, quadrupeds, low crawlers, and aerial flyers (`1.0s` TTL cached).
- **Planted-Feet Shield Raise (`V`), Shield Bash & Rim Skims:** Holding **`V`** plants your feet in an active guard stance (`1.0s` cooldown on release), pressing **Attack while holding `V`** performs a close-quarters **Shield Bash**, simultaneous multi-enemy strikes break your guard/poise, and overhead or edge blows skim off shield rims.
- **Anatomical Weakpoints & Weapon-Only Disarm:** Headshots (`>= 68%`), unified upper-arm/chest torso (`60%ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Å“74%`), belt-line legs (`<= 45%`), and dedicated weapon-hand disarm zones (`45%ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Å“65%` on armed actors only ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â disabled on weaponless creatures).
- **Dynamic 3-Segment Sweet Spots & Haft Shoves:** Every melee weapon dynamically computes `hilt`, `mid`, and `tip` sweet-spot ratios from its own stats and bounding box; point-blank strikes inside long reach land as wall-crushing haft shoves.
- **Equalized Combat Skill Progression & `F8` 4-State Dev Mode:** Melee weapon skills and Block level at a steady `0.42` XP pace (`0.85s` throttle), and pressing **`F8`** cycles live 3D hit coordinates, 5-point blade-fan visuals, 3D hitbox corners & weakpoint rings, and combat state resets.

## Compatibility & Load Order
Place `PrecisionAndMomentum.omwscripts` **near the bottom of your load order**:
- **N'Garde - Active Block and Parry:** Fully compatible! Precision & Momentum automatically detects `N'Garde`, scales shield-block fatigue cost by `0.65x` to prevent double stamina drain, and auto-defers `Hold V + Attack` Shield Bash to `N'Garde`'s built-in bash.
- **Can't Touch This - Combat Miss Feedback:** Fully compatible! Automatically suppresses overlapping block/deflect foley when `cantouchthis.omwscripts` is active.
- **Potential Character Progression / Leveling Mods:** Clean `SkillProgression` event chaining so attribute/potential XP tracks smoothly.
- **FriendlierFire / Protective Guards / Best Friends Forever:** Secondary cleave arcs automatically respect allied followers and neutral guards.
- **ReAnimation_v3 / Dynamic Actors / Devilish Riding:** Safe animation and mounted movement handoff.

## Install
1. Drop the folder into your OpenMW mods directory (or install through MO2).
2. Add the folder path to `openmw.cfg` as a `data="..."` entry.
3. Enable `PrecisionAndMomentum.omwscripts` under **Data Files** in the OpenMW Launcher.
4. Configure any setting in-game under **Options -> Scripts -> Precision and Momentum**.