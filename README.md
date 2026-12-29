# Dead Grid (`com.deadgrid.survival`)

A **3D open-world zombie survival game** built for **Android** in **Godot 4.4** (`Mobile` renderer, landscape).

## Key Features
- **3 Switchable Cameras:** Toggle anytime between **3rd-Person Over-the-Shoulder**, **1st-Person Immersive**, and **High Angled / Isometric** views.
- **Stylized Comic Low-Poly Visuals:** Custom cel-shading (`shaders/cel_toon.gdshader`), inverted-hull comic ink outlines (`shaders/ink_outline.gdshader`), and wet rain-rippled asphalt (`shaders/wet_road.gdshader`) with **Low / Medium / High** graphics presets.
- **Expanding Procedural Open World:** Chunk-streamed city & highway grid anchored by **6 story landmarks**:
  1. Gas Station Safehouse (`Fuel & Go`) — Fuel Valve + Workbench + Starter Pickup Truck
  2. Mercy Hospital — Antiviral Case
  3. East Police HQ — Armory Keycard + Bonus Pickup Truck
  4. Broken Overpass — C4 Charge
  5. North-East Radio Tower — Transponder
  6. Far-North Extraction Helipad — Final Extraction Beacon
  Plus random **supply drops**, wrecked cars, flickering ambulances, streetlamps, and loot crates.
- **10-Minute Day/Night & Dynamic Weather:** Moody late-afternoon/dusk transitions to dark night with fog, rain storms, lightning flashes, mounted flashlight, and night-boosted Runners/hordes.
- **Combat & Arsenal:** Pistol, SMG (unlockable), Shotgun, and M4 Rifle with muzzle flash, tracers, recoil, reload, and **Workbench attachments** (Silencer, Extended Mag, Red Dot, Heavy Barrel); silent melee Bat; Grenades, Molotovs, and horde-distracting Flares.
- **5 Zombie Archetypes:** Shamblers, Runners, Hulking Brutes, Crawlers, and Armored Riot-Gear zombies (frontal armor reduction!).
- **Survival & Vehicles:** Health, Stamina, Hunger, Thirst, and Noise/Stealth meter; drivable pickup trucks with headlights, fuel consumption, refueling, engine noise, and zombie roadkill.
- **Safehouse Respawn & Auto-Save:** Progress, quests, and upgrades persist automatically to `user://dead_grid_save.json`. Dying drops half your backpack loot at your death spot so you can recover it!
- **Procedural Audio Engine:** Built-in synthesized SFX & loops (gunshots, silencer, shotgun blast, reload, melee, zombie groans, brute roar, explosions, rain, engine hum, low-HP heartbeat).
- **Mobile Twin-Stick Controls:** Multitouch virtual move joystick, right-side drag-to-aim look area, circular mini-radar, tactile action cluster, and contextual vehicle driving HUD.

## Desktop Test Controls
- `WASD` move, `Click` window / `ESC` toggle mouse capture for look & fire
- `C` switch camera • `F` flashlight • `R` reload • `V` melee bat • `G` throw • `Q` cycle weapon • `E` drive pickup / open workbench

## Exporting to Android APK (Godot 4.4)
1. Open this folder (`project.godot`) in **Godot 4.4.1**.
2. Install **Android Export Templates** (`Editor → Manage Export Templates → Download and Install`).
3. Confirm Android SDK path (`Editor → Editor Settings → Export → Android`):
   - `ANDROID_HOME` is configured at `/opt/android-sdk` (JDK 21 at `/usr/lib/jvm/java-21-openjdk-amd64`).
4. Go to **Project → Export → Android** (preset `com.deadgrid.survival` is already configured in `export_presets.cfg`).
5. Click **Export Project** to build `build/dead-grid.apk`.

## Swapping Procedural Meshes for `.glb` Assets
All stylized low-poly models are constructed in [`scripts/mesh_factory.gd`](scripts/mesh_factory.gd). To upgrade any model (survivor, zombie, truck, or landmark), instantiate your imported `.glb` scene inside its matching `build_*` function while keeping the same root node, scale, and collision shapes.
