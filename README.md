**Title:** [Release] Precision & Momentum: Kinetic Combat & Hitbox Overhaul v1.1.0 (OpenMW 0.50 / 0.51+) — 3D Aimed Hitboxes, Weapon Cleaves, Directional Shields & Weapon-Class Armor Penetration

Hey everyone! I just pushed **v1.1.0** of **Precision & Momentum: Kinetic Combat & Hitbox Overhaul** for **OpenMW 0.50 / 0.51+** (with optional **VR** and **OpenMW 0.49** builds also available).

It's a pure OpenMW-Lua combat overhaul that makes melee and ranged combat positional, physical, and symmetrical across both the player and NPCs—without needing to touch vanilla weapon records or break mod compatibility.

### What's Included in v1.1.0
* **3D Aimed Body Hitboxes (Humanoids & Creatures):** Uses deterministic 3D bounding-box scaling and aim-pitch ray projection rather than RNG rolls—landing headshots (concussions or helmet glances), weapon-arm disarms, torso hits, and leg cripples.
* **2H Swing-Drag Cleaves & 1H Frontal Splash:** Two-handed sweeps cleave arcs with mid-swing dragging, while non-dagger 1H weapons hit up to 2 frontal targets on impact.
* **Directional Shield Hitboxes:** Physical `CarriedLeft` shield contact filtering with a 2.5s block cooldown, 70% 2H/Spear shield-crush chip damage, and a 45% Max HP incoming survival cap so NPCs don't one-shot you on high-damage spikes.
* **Distinct Weapon-Class Mechanics (Symmetrical for Player & NPCs):**
  * **Spears & Charged Daggers (0.40s+ hold):** 55% chance to pierce straight through slot armor mitigation.
  * **Bows, Crossbows & Thrown:** Flat 35% armor penetration on hit.
  * **Maces, Clubs, Staves & Warhammers:** Blunt trauma armor penetration (18%–35%) + direct fatigue shock + 1H blunt durability damage.
  * **1H & 2H Axes:** Heavy armor & shield condition degradation (15%–25% per hit) + STR/Axe-scaled penetration.
* **Unified Script Settings & Mod Compatibility:** Everything lives under a single **Options -> Scripts -> Precision & Momentum** menu, auto-detects **N'Garde** to avoid parry/block conflicts, and renders concussion effects underneath the HUD layer so **Slim Enemy Bars** and status bars stay crystal clear.

*(Note: If you ran into a quarantined file on Nexus earlier, a browser rename had appended `.UPDATED` to the archive—clean `.zip` files are live now!)*

* **Nexus Mods:** https://nexusmods.com
* **GitHub:** https://github.com

Would love to hear how the new weapon-class armor/fatigue profiles and 3D hitboxes feel in your load orders!
