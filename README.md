# Precision and Momentum: Kinetic Combat (OpenMW)

A kinetic melee combat overhaul for *The Elder Scrolls III: Morrowind* on OpenMW 0.51+, featuring weapon-arc hitboxes, body weakpoints, and two-handed mid-swing weapon dragging.

## Overview
*Precision and Momentum: Kinetic Combat* shifts Morrowind's melee combat away from static center-screen checks toward spatial, momentum-driven fights. Weapon reach, swing angles, turning into two-handed strikes, and where your attacks connect all shape every encounter.

## What's Included
* **Precision and Momentum (Core):** Adds two-handed mid-swing weapon dragging, kinetic momentum, and body weakpoint mechanics.
* **Kinetic Hitbox Module:** Replaces static hit checks with physical weapon swing arc detection so spacing, reach, and footwork determine hits.
* **Slim Enemy Bars Compatibility Patch (Optional):** Ensures clean enemy health and status bar behavior when using **Slim Enemy Bars** by fasmods alongside *Precision and Momentum*.

## Features
* **Precision Hitboxes:** Strikes register along your actual weapon swing trajectory rather than simple dice-roll cones.
* **Body Weakpoints:** Hit specific zones on enemies for localized impact and precision strikes.
* **Two-Handed Mid-Swing Weapon Dragging:** Turn into your swings with two-handed weapons to drag your hitbox arc mid-attack, catch moving enemies, and control crowd spacing.
* **Built for OpenMW 0.51+:** Built cleanly around OpenMW's modern Lua API.

## Requirements
* **OpenMW 0.51+**

## Installation
1. Download the `.zip` archives you need from the [Releases](../../releases) page.
2. Extract the mod folder(s) into your OpenMW mods directory.
3. Add the folder path(s) to your `openmw.cfg` (or register them under **Data Directories** in the OpenMW Launcher).
4. Enable the `.omwscripts` file(s) in the **Content Files** tab.
   * *Load Order Note:* If using the **Slim Enemy Bars** patch, load it after both *Precision and Momentum* and *Slim Enemy Bars*.

## Compatibility
* **Slim Enemy Bars** by fasmods — Supported via the optional compatibility patch on the [Releases](../../releases) page.
* Compatible with most texture, mesh, and quest mods that do not override the same OpenMW combat Lua hooks.

## License & Credits
* **Author:** muahwii
* **License:** Released under the [MIT License](LICENSE). You are free to use, modify, and include this mod in modpacks or forks as long as credit is kept.
* Bug reports, feedback, and pull requests are welcome via the [Issues](../../issues) tab.
