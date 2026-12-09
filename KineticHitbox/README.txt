# Precision and Momentum: Kinetic Combat (OpenMW)

A kinetic melee combat overhaul for *The Elder Scrolls III: Morrowind* on OpenMW 0.51+, featuring physical hitbox detection, body weakpoints, and two-handed mid-swing weapon dragging.

## Overview
*Precision and Momentum: Kinetic Combat* replaces Morrowind's static, single-box melee checks with responsive, spatial combat. Where your weapon travels, how you turn into your swings, and which part of an enemy you strike all directly impact your fights.

## Features
* **Precision Hitbox Detection:** Attacks register based on actual weapon swing trajectories and spatial contact rather than simple center-screen dice checks, making spacing, footwork, and weapon reach matter.
* **Body Weakpoints:** Strike specific hit zones on enemies for localized impact and rewarding precision attacks.
* **Two-Handed Mid-Swing Weapon Dragging:** Turn into your swings with two-handed weapons to drag your hitbox arc mid-attack, catch moving targets, and control crowd spacing.
* **Built for OpenMW 0.51+:** Uses OpenMW's modern Lua API for smooth, lightweight combat handling.

## Requirements
* **OpenMW 0.51+**

## Installation
1. Download the latest release `.zip` from the [Releases](../../releases) page.
2. Extract the folder into your OpenMW mods directory.
3. Add the mod folder path to your `openmw.cfg` (or register it under **Data Directories** in the OpenMW Launcher).
4. Enable `PrecisionAndMomentum.omwscripts` *(replace with your exact `.omwscripts` filename)* in the **Content Files** tab.

## Compatibility
* **Slim Enemy Bars** by fasmods — Compatible, with an optional patch available for cleaner enemy bar feedback during combat.
* Compatible with most texture, mesh, and quest mods that do not override the same OpenMW combat Lua hooks.

## Credits & Permissions
* **Author:** muahwii
* Bug reports, hitbox feedback, and pull requests are welcome via the [Issues](../../issues) tab.
