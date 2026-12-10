# Mod Portal description (copy-paste)

Paste everything **below the horizontal rule** into the Factorio Mod Portal **Description** field.

Images point at `raw.githubusercontent.com` on the `public` branch (`media/` is repo-only and omitted from the release ZIP). After updating gallery assets (e.g. `combat_style_gui.png`), copy them to `public/media/` on that branch before updating the Portal description.

### Quick gallery URLs

```
https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/activate.gif
https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/combat_style_gui.png
https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/scout_paths.png
https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/fleet_manager.png
https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/restocking.png
```

---

# Spidertron Hunter

> **Give your Spidertrons a mission.**

[![Fuel the Hunt on Ko-fi](https://img.shields.io/badge/Ko--fi-Fuel%20the%20Hunt-FF5E5B?style=for-the-badge&logo=ko-fi&logoColor=white)](https://ko-fi.com/tonyagua)

Put your idle Spidertrons to work. Hunters track down and destroy enemy bases, Scouts chart unexplored terrain, and both head home on their own to repair and restock—all driven by vanilla Spidertron autopilot.

Designed to feel like a natural extension of vanilla gameplay, the focus is automation, not stronger Spidertrons.

---

## Highlights

- 🤖 Autonomous Hunter and Scout AI
- 🏠 Automatically returns home to repair and restock
- 🔫 Returns home when ammo runs low (configurable %)
- 🛡️ Tactical retreat with optional re-engage
- 🧠 Threat awareness: hunters skip nests with more worms than they can survive, and pull back mid-fight if a nest turns out worse than judged
- 🔔 Alerts when a spidertron retreats, gets stuck or is destroyed (click the alert to jump to it)
- 🧭 Scout mode explores and discovers enemy bases
- 👥 Fleet Manager for controlling multiple Spidertrons
- 🚧 Guard zones: draw an area and your hunters patrol and defend it
- 🗺️ Built-in lake-aware **Ctrl+right-click** pathing (no other spider mods required)
- 🕷️ Uses vanilla Spidertron autopilot
- 🌐 Multiplayer compatible
- ⚡ UPS-conscious

---

## Gallery

![Enable Hunter AI on multiple spidertrons](https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/activate.gif)

*Enable Hunter AI on multiple Spidertrons at once.*

---

![Spidertron Hunter settings panel](https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/combat_style_gui.png)

*Vertical panel beside the Spidertron inventory: Mode, combat Style (Hold / Strafe / Circle / Flank), Set/Clear home, and AI status.*

---

![Scout paths](https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/scout_paths.png)

*Scouts automatically explore lakes, coastlines, and unexplored terrain while avoiding combat.*

---

![Fleet Manager](https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/fleet_manager.png)

*Manage every Spidertron on the current surface from one window — including Ctrl-click Scout enable and Hunter/Scout counts.*

---

![Hunters restocking](https://raw.githubusercontent.com/ashlessscythe/SpidertronHunter/public/media/restocking.png)

*Hunters hunker down at home while they restock and repair — a glowing dome shows who is waiting for supplies.*

---

# Quick Start

1. Research **Spidertron**.
2. Select one or more Spidertrons with a Spidertron Remote.
3. Set **Mode → Hunter** or **Scout**.
4. Hunter AI records the Spidertron's current position as **Home**.
5. Sit back and let them work.

### Keyboard shortcuts

- **Ctrl+Shift+H** — Toggle Hunter AI
- **Ctrl+Shift+M** — Open Fleet Manager
- **Alt+Shift+A** — Scout Remote

---

# Hunter Mode

```
Patrol
→ Search
→ Move
→ Attack
→ Linger
→ Return Home
→ Restock
→ Re-engage (optional)
→ Patrol
```

Hunters automatically:

- Search for nearby enemy bases
- Navigate around lakes using vanilla pathfinding
- Fight using configurable combat styles
- Avoid acid puddles
- Retreat when hull or shields fall below configurable thresholds, or when the nest being attacked proves too strong (threat awareness)
- Return home when any weapon type drops to Restock ammo % of its logistic request (default 20), or fuel (burner spidertrons) drops to Restock fuel %
- Return home for repairs and logistics
- Optionally return to the previous battle and continue hunting

### Hunter remote

Right-click issues a straight vanilla autopilot path (as before).

`Ctrl`+right-click uses Hunter's **built-in** lake-aware pathfinder (no other spider mods required; works with AI on or off): ground clicks travel then resume hunting when AI is enabled; enemy clicks path then engage.

---

# Scout Mode

```
Explore
→ Chart Fog
→ Discover Enemies
→ Return Home
→ Restock
→ Resume
```

Scouts are dedicated exploration units.

They:

- Never engage enemies
- Chart unexplored terrain
- Discover enemy bases for Hunters
- Maintain standoff distance from biters
- Return home automatically

Scout mode requires:

- No ammunition
- No Personal Laser Defense equipment

If a Scout begins zig-zagging, it is usually avoiding nearby enemies. Send a Hunter group to clear the area.

---

# Fleet Manager

Open with **Ctrl+Shift+M**.

Spidertrons are grouped by entity label (or prototype name if unlabeled). Each group card shows active Hunter/Scout counts (e.g. `2H, 1S`).

Each group provides:

- **Follow** — Group follows the player
- **Remote** — Select the group with a Spidertron Remote
- **Home** — Return home (`Ctrl`-click sets current position as Home)
- **Show Group** — Jump to the group using remote view
- **Settings** — Open one Spidertron's settings
- **AI Toggle** — Enable Off as Hunter, or disable if all are on. `Ctrl`-click enables Off members as Scout (armed spiders are refused)
- **Guard Zone** — Draw areas for the group to patrol (`Ctrl`-click removes all of its zones)
- **Pin** — Keep the window open while using remotes or Spidertron GUIs

---

# Guard Zones

Give a group of hunters an area to defend.

1. Enable Hunter AI on the group.
2. Open the Fleet Manager and click the group's **Guard Zone** button.
3. Drag a rectangle on the map. Drag again to add more zones; right-drag removes one.

How they cover it:

- Patrol points are placed automatically from the zone size and the number of hunters, and kept off water
- Large zones are split into sectors; with many hunters, each holds its own point
- Several zones are shared out by size, and with fewer hunters than zones each covers more than one
- Hunters pause at each point (3 seconds by default)
- They only attack enemies inside their zones; a target you pick with the remote is still followed
- They go home to restock or repair, then come back. While one is away, the others in its group take over its sector, and the sectors are split again when it returns

Point spacing and pause length are in the mod's map settings.

---

# Scout Controls

### Vanilla Spidertron Remote

Click the map to choose an exploration focus.

This clears queued waypoints and begins autonomous exploration around the selected area.

`Ctrl`+right-click uses a lake-aware path when setting focus.

### Scout Remote

Use **Alt+Shift+A** to place Scout waypoints.

Waypoints are completed in order before autonomous exploration resumes.

`Ctrl`+right-click appends a waypoint with lake-aware pathing.

Available exploration algorithms:

- Frontier
- Lawnmower
- Spiral

---

# Why Spidertron Hunter?

Spidertron Hunter extends vanilla Spidertrons instead of replacing them.

Spidertrons still require:

- Ammunition
- Equipment
- Power
- Repairs
- Logistics

The AI simply gives idle Spidertrons useful jobs without changing their underlying balance.

---

# Compatibility

Requires **Factorio 2.1**. Going forward, development and releases target 2.1 only (Factorio 2.0 is not supported).

Optional compatibility is included for:

- Spidertron Patrols
- Spidertron Enhancements
- Space Age

**Lake-aware Ctrl+right-click** is built into Hunter (own pathfinder and building-collision data). You do not need Enhancements or Patrols for pathing.

When Hunter AI is enabled alongside Spidertron Patrols, patrol control is temporarily switched to manual so both mods don't compete for Spidertron autopilot. Previous behavior is restored when Hunter AI is disabled.

---

# Features

- Autonomous Hunter AI
- Autonomous Scout AI
- Fleet Manager
- Guard zones with automatic patrol points
- Built-in lake-aware Ctrl+right-click pathing (AI on or off)
- Vertical spidertron settings panel (Mode, Style, Home)
- Shared enemy discovery cache
- Automatic target acquisition
- Automatic return home
- Logistics-aware restocking
- Low-ammo return (configurable %)
- Repair waiting with timeout protection
- Tactical retreat
- Optional re-engage
- Configurable combat styles
- Multiple exploration algorithms
- Runtime configurable
- Multiplayer compatible
- UPS-conscious incremental scanning

---

# Development

Spidertron Hunter is developed using AI-assisted tooling.

All architecture, implementation, testing, balancing, and release decisions are reviewed before publication.

---

# Fuel the Hunt

If you enjoy the mod, you can keep the hunt going by chipping in on Ko-fi:

https://ko-fi.com/tonyagua

---

# Source

GitHub

https://github.com/ashlessscythe/SpidertronHunter

Issue reports and suggestions are welcome.
