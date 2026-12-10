# Precision and Momentum: Kinetic Combat

**A different approach to combat in The Elder Scrolls III: Morrowind.**

Precision and Momentum is an ongoing combat overhaul for OpenMW, built around the idea that weapon choice, positioning, attack direction, and physical impact should matter in combat.

Instead of relying on basic hit calculations, the project introduces a more detailed combat system where attacks interact with individual body parts, armor coverage, shields, and enemy positioning.

The project includes separate releases for standard OpenMW and OpenMW VR, with additional compatibility patches for other mods.

---

## Available Releases

### Standard OpenMW

The original version of Precision and Momentum, featuring spatial hit detection, weapon-specific armor mechanics, directional blocking, and momentum-based cleaving.

**Supported versions:** OpenMW 0.49, 0.50, and 0.51+.

### OpenMW VR

An adapted version designed around physical VR combat.

Includes controller-based attack direction, physical dagger swing detection, and adjustments for stereoscopic VR displays.

**Supported version:** OpenMW 0.51 VR.

---

## Additional Patches

### Transporter Lights – Stale Object Fix

A small compatibility patch addressing invalid object references in Transporter Lights - OpenMW.

Designed to prevent errors when cached transporter NPC references become unavailable during gameplay.

---

## Project Goals

The main focus of Precision and Momentum is to make combat more dynamic without simply increasing damage values or enemy health.

Weapon types should feel different, armor should provide protection based on where an attack lands, and positioning should influence how encounters play out.

The project is also intended to work alongside other OpenMW gameplay modifications rather than replace every part of the existing combat ecosystem.

---

## Development

**Current main release:** 1.1.0

**VR release:** 1.1.0-VR

Development is ongoing, with continued work on combat behavior, compatibility, and improvements to the underlying Lua systems.

---

## Credits

SlimEnemyBars by fasmods for enemy health bar integration and UI layer compatibility.

