# Precision & Momentum: Kinetic Combat & Hitbox Overhaul (v1.9.1)

**For OpenMW 0.50 / 0.51 / 0.52+** *(if you're on OpenMW 0.49, grab the 0.49 backport from my Nexus profile instead so it doesn't throw Lua errors).*

This is a pure-Lua combat overhaul for OpenMW that adds 3D weapon hitboxes, multi-target cleave, sweet spots, poise breaks, blade clashes, arrow deflecting, lingering concussion injuries, and optional enemy combat spacing. Everything runs through `.omwscripts` with **no `.esp` edits**, so it works out of the box with Tamriel Rebuilt, Project Cyrodiil, SHotN, and modded weapons.

---

## What It Does

* **3D Hitboxes, Cleave & Chop Geometry:** Swings trace real 3D arcs with wall and floor collision checks so you don't hit through walls, while wide swings cleave multiple enemies (with ally-safe cleave protection in active fights). Strikes in the final **25%** of a swing window taper into grazing hits, and pitching sharply upward or downward tightens your horizontal sweep into a vertical chop cone so narrow corridors don't constantly clank walls.
* **Sweet Spots & Haft Shoves:** Hitting with the sweet spot of your weapon deals bonus armor crush. Getting crowded inside a long weapon's minimum reach turns your swing into a haft shove that knocks enemies back and crushes them against walls.
* **Swing, Stance & Stamina Commitment:** Sprinting is subtly suppressed during active melee swings, weapon-draw/sheathe stance transitions (`0.35s`), and below **15% Fatigue** (along with a `+15%` exhausted swing recovery drag), while keeping normal walking and strafing completely free.
* **Momentum, Poise & Blade Clashes:** Chaining clean hits builds momentum stacks and breaks enemy poise. Swinging at the same time as an enemy clashes blades with sparks and recoil.
* **Locational Hits, Concussions & Armor Denting:** Headshots, limb trauma, shield-rim bypass angles, stowed shields blocking rear hits, and progressive armor denting. Headshot concussions use a **10% base proc chance** plus a **heavy-hit and cumulative trauma threshold** scaled down by **Block skill** and **helmet armor rating** (capped at **95% reduction** so there's always a 5% risk floor), causing a brief acute stun followed by a lingering **40% partial blind** until you heal, rest, or pray at a shrine.
* **Arrow Slicing & Catching:** Swing your weapon or use unarmed to slice or catch incoming arrows mid-air.
* **Tactical Enemy Spacing (Optional):** Hostile NPCs manage weapon reach, flank, and falter when their poise breaks during combat. Can be turned off right at the top of the settings menu.

---

## Install

1. Drop the folder into your OpenMW mods directory (or install through MO2).
2. Add the folder path to your `openmw.cfg` as a `data="..."` line.
3. Check `PrecisionAndMomentum.omwscripts` in the OpenMW Launcher under **Data Files**.
4. Tweak or disable any feature in-game under **Options -> Scripts -> Precision and Momentum**.

---

## Latest Update (v1.9.1)

* Reworked headshot concussions to a 10% base proc chance plus a heavy-hit and cumulative head-trauma threshold (scaled with Max HP), mitigated by Block skill (stronger with a shield) and helmet armor rating up to a 95% cap.
* Updated concussions into a two-stage injury: brief acute full blindness on impact transitioning into a lingering 40% partial blindness until healed, rested, or cleansed at a shrine (with a 6s post-cure grace cooldown).
* Added subtle swing commitment that suppresses sprinting strictly during active melee swing wind-up, release, and weapon-draw/sheathe stance transitions without locking walking or strafing.
* Added fatigue-gated sprint lockout and +15% swing recovery drag when Fatigue drops below 15% until stamina recovers above 20%.
* Added late-arc grazing falloff (75% damage/stagger in the final 25% of a swing window) and automatic vertical chop cones when pitching sharply upward or downward.
* Fixed 10 stability and balance bugs across NPC helmet headshot scaling, directional/elevation damage application, disarm/weapon-pickup imports, 1H ally cleave checks, and Creature animation checks.