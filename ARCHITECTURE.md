# Sovereign Front — Phase 1 Architecture Specification

A Play Store-ready, mobile-first 2D turn-based grand strategy engine built on **Godot 4.8 (GL Compatibility / GLSL ES 3.00)** with strictly typed GDScript, strict MVC separation, and mod-ready data loading from Day 1.

---

## 1. Directory Layout

```text
res://
├── project.godot                        # 1280x720 canvas_items/expand, landscape, GL Compatibility
├── ARCHITECTURE.md                      # This document
├── scenarios/
│   └── default/                         # Built-in base scenario (overridable via user://mods/)
│       ├── provinces_id.png             # 2048x1024 RGBA8 non-anti-aliased 16-bit province ID map
│       ├── relief_map.png               # 2048x1024 RGB8 grayscale hillshade + bathymetry relief
│       ├── provinces.json               # Province topology, terrain, centroids, adjacency (v1.0.0)
│       └── scenario.json                # Nations, starting ownership, active occupations (v1.0.0)
├── shaders/
│   └── cartographic_map.gdshader        # GPU cartographic map shader (borders, stripes, shimmer, glow)
├── themes/
│   └── war_room_theme.tres              # Tactical War-Room theme (dark slate + brushed brass + parchment)
├── scenes/
│   ├── Main.tscn                        # Verification shell (WorldMap + safe-area War-Room HUD)
│   ├── WorldMap.tscn                    # Map sprite, shader material, Camera2D, LOD labels layer
│   └── ui/
│       └── ProvinceInspector.tscn       # Bottom War-Room inspector card (>= 48x48px touch targets)
├── scripts/
│   ├── autoload/
│   │   └── event_bus.gd                 # Global typed signal bus (UI/View decoupling only)
│   ├── engine/                          # PURE HEADLESS SIMULATION (ZERO Node/Scene/UI/EventBus imports)
│   │   ├── province_data.gd             # ProvinceData (RefCounted)
│   │   ├── nation_data.gd               # NationData (RefCounted)
│   │   ├── world_state.gd               # WorldState (RefCounted) — graph validation, centers, ownership
│   │   ├── data_loader.gd               # DataLoader (RefCounted) — res:// + user://mods/ resolution
│   │   └── palette_encoder.gd           # PaletteEncoder (RefCounted) — 256x2 RGBA8 byte encoder
│   ├── map/
│   │   ├── map_marker.gd                # Programmatic vector capital star & VP diamond markers
│   │   └── world_map.gd                 # Camera inertia, pinch zoom, O(1) picking, dynamic LOD labels
│   ├── ui/
│   │   ├── safe_area_margin.gd          # Android cutout safe-area MarginContainer
│   │   ├── flag_badge.gd                # Procedural vector nation flag badge
│   │   ├── province_inspector.gd        # Province detail card + neighbor chips + occupation toggle
│   │   └── main_controller.gd           # Composition root wiring DataLoader, WorldState, Map, UI
│   └── tools/
│       ├── world_generator.gd           # Deterministic headless generator (SceneTree)
│       └── build_war_room_theme.gd      # Headless theme resource generator (SceneTree)
└── tests/
    └── verify_phase1.gd                 # Automated headless assertions for assets, graph, MVC, mods
```

---

## 2. Strict MVC Separation

```mermaid
flowchart LR
    subgraph Model["Model (res://scripts/engine/ — Pure RefCounted)"]
        DL["DataLoader"]
        WS["WorldState"]
        PD["ProvinceData"]
        ND["NationData"]
        PE["PaletteEncoder"]
    end

    subgraph Bus["Decoupling Layer"]
        EB["EventBus Autoload"]
    end

    subgraph View["View (res://scenes/ & scripts/map/, scripts/ui/)"]
        WM["WorldMap + Shader"]
        PI["ProvinceInspector"]
        MC["MainController"]
    end

    DL --> WS
    WS --> PD
    WS --> ND
    WS --> PE
    MC --> DL
    MC --> WS
    MC <--> EB
    WM <--> EB
    PI <--> EB
    WM --> PE
```

**Hard Boundary Rule:** No file under `res://scripts/engine/` may reference `Node`, `Control`, `CanvasItem`, `SceneTree`, `Texture2D`, `ShaderMaterial`, or `EventBus`. Every simulation class extends `RefCounted` and can execute directly in headless servers, CLI tests, or AI workers.

---

## 3. EventBus Signal Catalog (`res://scripts/autoload/event_bus.gd`)

| Signal | Arguments | Emitter(s) | Listener(s) | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| `scenario_loaded` | `scenario_id: String` | `MainController` | `WorldMap`, future HUD | Notifies views that a fresh `WorldState` is ready. |
| `province_selected` | `province_id: int` | `WorldMap`, `ProvinceInspector` | `WorldMap`, `ProvinceInspector`, `MainController` | Updates shader highlight (`selected_province_id`) and opens/refreshes inspector card (`-1` clears). |
| `province_hovered` | `province_id: int` | `WorldMap` | `WorldMap` | Subtle desktop hover lift (`hovered_province_id`). |
| `province_double_tapped` | `province_id: int` | `WorldMap` | `WorldMap`, future panels | Smooth camera zoom-to-province trigger. |
| `map_palette_dirty` | *(none)* | `MainController` | `WorldMap` | Triggers fast 2 KB `ImageTexture.update()` of `owner_palette_tex`. |
| `camera_zoom_changed` | `zoom_level: float` | `WorldMap` | `WorldMap`, future minimap | Drives dynamic LOD label/marker alpha and inverse-zoom scaling. |
| `focus_province_requested` | `province_id: int` | `ProvinceInspector` | `WorldMap` | Smoothly pans and zooms camera to the target province centroid. |
| `reset_camera_requested` | *(none)* | `MainController` | `WorldMap` | Resets camera to full-world fit zoom and map center. |
| `toggle_occupation_requested` | `province_id: int` | `ProvinceInspector` | `MainController` | Mutates `WorldState` occupier for live wartime frontline verification. |

---

## 4. Data-Driven & Mod-Ready Resolution

All scenario JSON and PNG assets are loaded via `DataLoader.resolve_asset_path(filename, scenario_id, active_mods)` using **raw bytes** (`FileAccess.get_file_as_bytes` + `Image.load_png_from_buffer`) so ID maps never suffer VRAM compression corruption and mods work out-of-the-box without Godot re-import.

Resolution precedence (highest priority first):
1. `user://mods/<mod_n>/scenarios/<scenario_id>/<filename>`
2. `user://mods/<mod_n>/<filename>`
3. ... (remaining mods in reverse order; last active mod wins)
4. `res://scenarios/<scenario_id>/<filename>` (built-in fallback)

---

## 5. Binary Map & Palette Encoding

### `provinces_id.png` (2048×1024, `RGBA8`, nearest-filtered)
- **ID Decoding:** `id = r + (g * 256)` (16-bit unsigned ID supporting up to 65,535 provinces; `b = 0`, `a = 255`).
- `id == 0`: Impassable deep map border.
- `id 1..100`: Organic land provinces across 3 continents and 3 strategic island chains.
- `id 101..124`: Navigable sea zones and chokepoint straits (`is_sea: true`).

### `owner_palette_tex` (256×2, `RGBA8`, nearest-filtered — 2 KB total)
- **Row 0 (`y = 0`) — Base / Owner Color & Cell Type:**
  - `RGB`: Owner nation color (or ocean/strait tint for sea zones; dark slate for border ID `0`).
  - `A`: `0` = impassable border, `128` = navigable sea zone, `255` = land province.
- **Row 1 (`y = 1`) — Occupier Color & Status Flags:**
  - `RGB`: Occupier nation color (matches Owner RGB when unoccupied).
  - `A`: 8-bit bitfield:
    - Bit `0` (`1`): `is_occupied` (`occupier_id != owner_id`) → draws diagonal animated frontline stripes.
    - Bit `1` (`2`): `is_fogged` → darkens territory under future Fog of War.
    - Bit `2` (`4`): `is_highlighted` → subtle highlight tint for diplomacy/supply map modes.

---

## 6. JSON Schema Specifications (`schema_version: "1.0.0"`)

### `provinces.json`
```json
{
  "schema_version": "1.0.0",
  "map_width": 2048,
  "map_height": 1024,
  "land_count": 100,
  "sea_count": 24,
  "provinces": [
    {
      "id": 1,
      "name": "Aldenholm",
      "is_sea": false,
      "is_coastal": true,
      "adjacent_sea_zones": [101],
      "terrain": "urban",
      "base_tax": 6,
      "base_manpower": 5,
      "supply_limit": 24,
      "is_vp": true,
      "center_x": 412.5,
      "center_y": 308.0,
      "neighbors": [2, 3, 101]
    }
  ]
}
```
Supported `terrain` values: `"plains"`, `"forest"`, `"hills"`, `"mountains"`, `"urban"`, `"marsh"`, `"desert"`, `"ocean"`, `"strait"`.

### `scenario.json`
```json
{
  "schema_version": "1.0.0",
  "scenario_id": "default",
  "name": "Shattered Crowns — 1936",
  "start_turn": 1,
  "nations": [
    {
      "id": "valoria",
      "name": "Kingdom of Valoria",
      "adjective": "Valorian",
      "color_hex": "#B8473E",
      "ideology": "Monarchy",
      "capital_id": 1,
      "treasury": 420,
      "manpower": 65000,
      "starting_provinces": [1, 2, 3],
      "flag_pattern": "tricolor_v",
      "flag_colors": ["#B8473E", "#EDE2C8", "#2B3D54"]
    }
  ],
  "active_occupations": [
    { "province_id": 12, "occupier_id": "iron_pact" }
  ]
}
```
Supported `flag_pattern` values: `"tricolor_v"`, `"tricolor_h"`, `"nordic_cross"`, `"canton"`, `"saltire"`, `"bicolor_star"`.

---

## 7. 60 FPS Mobile Performance Budget (16.67 ms / frame)

Target baseline: Mid-range Android (Snapdragon 680 / Adreno 610, 1280×720–2400×1080, GL Compatibility / OpenGL ES 3.0).

| Subsystem | Frame Budget | Implementation Strategy |
| :--- | :--- | :--- |
| Cartographic Map Shader (GPU) | `<= 5.5 ms` | Single full-screen quad draw call; 4+4 nearest ID taps for dynamic borders; `texelFetch` 256×2 palette lookup; zero branching loops. |
| Dynamic LOD Labels & Markers | `<= 1.5 ms` | Static pre-instantiated pool (10 nation labels + VP/capital markers); updates alpha/scale only when `zoom` changes; zero per-frame allocations. |
| War-Room UI & Safe-Area Chrome | `<= 2.0 ms` | Static `StyleBoxFlat` theme (`war_room_theme.tres`); inspector card refreshes only on `province_selected` or occupation toggle. |
| CPU Picking & Inertia Camera | `<= 0.3 ms` | O(1) pixel lookup directly on cached `_id_image`; inertia decay uses simple scalar math in `_process`. |
| Palette Texture Sync (on mutation) | `< 0.1 ms` | 2 KB `RGBA8` upload only when `map_palette_dirty` emits (zero per-frame uploads). |
| OS / Swap / Headroom | `>= 7.27 ms` | Preserves thermal headroom and battery efficiency for long mobile strategy sessions. |

### Memory / VRAM Footprint (Phase 1)
- `provinces_id.png` (CPU cached `Image` + GPU `ImageTexture`, `2048×1024 RGBA8`): `8 MB CPU + 8 MB GPU = 16 MB`
- `relief_map.png` (`2048×1024 RGB8` GPU mipmapped texture): `~8 MB GPU`
- `owner_palette_tex` (`256×2 RGBA8`): `2 KB`
- `WorldState` (124 provinces + 10 nations): `< 250 KB`
- **Total Phase 1 Resident Footprint:** `~25 MB` (well below Play Store 150 MB baseline budget).
