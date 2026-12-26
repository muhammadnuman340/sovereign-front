#!/usr/bin/env python3
"""
Deterministic real-world geographic map generator for Sovereign Front's
"Gunpowder Empires: 1526" scenario using public-domain Natural Earth 50m coastlines.

Outputs (to both res://scenarios/gunpowder_empires_1526/ and user://mods/gunpowder_empires_1526/):
  - provinces_id.png  (2048x1024 RGBA8, filter_nearest ID encoding: id = R + G*256)
  - relief_map.png    (2048x1024 RGB8 grayscale hillshade + ocean bathymetry)
  - provinces.json    (100 land provinces + 24 sea zones with verified interior centroids)
  - scenario.json     (updated capital_id & starting_provinces; preserves diplomacy/armies/meta)
"""

import collections
import heapq
import json
import math
import os
import random
import urllib.request
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

NE_URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_50m_land.geojson"
NE_CACHE = Path("/tmp/ne_50m_land.geojson")

REPO_ROOT = Path("/home/antigravity")
RES_OUT = REPO_ROOT / "scenarios" / "gunpowder_empires_1526"
USER_OUT = Path.home() / ".local" / "share" / "godot" / "app_userdata" / "Sovereign Front" / "mods" / "gunpowder_empires_1526"

MAP_W = 2048
MAP_H = 1024
FRAME_PX = 20

# Coarse grid for fast deterministic BFS, relief & centroid calculation.
SCALE = 2
CW = MAP_W // SCALE   # 1024
CH = MAP_H // SCALE   # 512

# Geographic bounds covering Central Europe, Mediterranean, Ottoman, Safavid,
# Mamluk, Arabia, Mughal India, Rajputana, Deccan, Vijayanagara & Sri Lanka.
LON_MIN = 8.0
LON_MAX = 92.0
LAT_MIN = 5.0
LAT_MAX = 50.0


def lonlat_to_xy(lon: float, lat: float, w: int = MAP_W, h: int = MAP_H):
    x = FRAME_PX * (w / MAP_W) + (lon - LON_MIN) / (LON_MAX - LON_MIN) * (w - 2 * FRAME_PX * (w / MAP_W))
    y = FRAME_PX * (h / MAP_H) + (LAT_MAX - lat) / (LAT_MAX - LAT_MIN) * (h - 2 * FRAME_PX * (h / MAP_H))
    return x, y


def xy_to_lonlat(x: float, y: float, w: int = MAP_W, h: int = MAP_H):
    fp = FRAME_PX * (w / MAP_W)
    lon = LON_MIN + (x - fp) / (w - 2 * fp) * (LON_MAX - LON_MIN)
    lat = LAT_MAX - (y - fp) / (h - 2 * fp) * (LAT_MAX - LAT_MIN)
    return lon, lat


# 100 exact historical land provinces across 10 empires (id = 1..100).
# Tuple: (nation_id, name, lon, lat, terrain, is_vp, base_tax, base_manpower, is_capital)
LAND_SEEDS = [
    # --- Ottoman Empire (17) ---
    ("ottoman", "Constantinople", 28.98, 41.01, "urban", True, 7, 6, True),
    ("ottoman", "Edirne",         26.56, 41.67, "plains", True, 4, 4, False),
    ("ottoman", "Belgrade",       20.46, 44.81, "plains", True, 4, 4, False),
    ("ottoman", "Bursa",          29.06, 40.19, "hills", True, 4, 4, False),
    ("ottoman", "Aleppo",         37.16, 36.20, "desert", True, 5, 4, False),
    ("ottoman", "Sofia",          23.32, 42.70, "mountains", False, 3, 3, False),
    ("ottoman", "Salonika",       22.94, 40.64, "plains", False, 4, 3, False),
    ("ottoman", "Athens",         23.73, 37.98, "hills", False, 3, 3, False),
    ("ottoman", "Bucharest",      26.10, 44.43, "plains", False, 3, 4, False),
    ("ottoman", "Moldavia",       27.60, 47.16, "forest", False, 2, 3, False),
    ("ottoman", "Crimea",         34.10, 44.95, "plains", False, 3, 3, False),
    ("ottoman", "Smyrna",         27.14, 38.42, "plains", False, 4, 3, False),
    ("ottoman", "Ankara",         32.86, 39.93, "hills", False, 3, 4, False),
    ("ottoman", "Konya",          32.49, 37.87, "plains", False, 3, 3, False),
    ("ottoman", "Trebizond",      39.72, 41.00, "mountains", False, 3, 3, False),
    ("ottoman", "Erzurum",        41.27, 39.90, "mountains", False, 2, 3, False),
    ("ottoman", "Mosul",          43.13, 36.34, "hills", False, 3, 3, False),

    # --- Habsburg Archduchy (10) ---
    ("habsburg", "Vienna",    16.37, 48.21, "urban", True, 6, 5, True),
    ("habsburg", "Prague",    14.43, 50.00, "urban", True, 5, 4, False),
    ("habsburg", "Buda",      19.04, 47.50, "plains", True, 4, 4, False),
    ("habsburg", "Graz",      15.44, 47.07, "mountains", True, 3, 3, False),
    ("habsburg", "Innsbruck", 11.40, 47.27, "mountains", False, 3, 3, False),
    ("habsburg", "Salzburg",  13.05, 47.80, "mountains", False, 3, 3, False),
    ("habsburg", "Pressburg", 17.11, 48.15, "plains", False, 3, 3, False),
    ("habsburg", "Moravia",   16.61, 49.20, "forest", False, 3, 3, False),
    ("habsburg", "Silesia",   17.03, 50.00, "forest", False, 3, 3, False),
    ("habsburg", "Zagreb",    15.98, 45.81, "hills", False, 3, 3, False),

    # --- Republic of Venice (9) ---
    ("venice", "Venice",   12.32, 45.44, "urban", True, 7, 4, True),
    ("venice", "Ragusa",   18.09, 42.65, "hills", True, 4, 3, False),
    ("venice", "Candia",   25.15, 35.34, "hills", True, 3, 3, False),
    ("venice", "Cyprus",   33.38, 35.17, "plains", True, 4, 3, False),
    ("venice", "Milan",     9.19, 45.46, "plains", False, 5, 4, False),
    ("venice", "Florence", 11.25, 43.77, "hills", False, 5, 3, False),
    ("venice", "Rome",     12.50, 41.90, "urban", False, 5, 3, False),
    ("venice", "Naples",   14.27, 40.85, "hills", False, 4, 4, False),
    ("venice", "Sicily",   14.02, 37.60, "hills", False, 4, 3, False),

    # --- Safavid Persia (12) ---
    ("safavid", "Tabriz",     46.29, 38.08, "urban", True, 6, 5, True),
    ("safavid", "Isfahan",    51.67, 32.65, "urban", True, 6, 5, False),
    ("safavid", "Qazvin",     50.00, 36.27, "hills", True, 4, 4, False),
    ("safavid", "Herat",      62.20, 34.35, "hills", True, 4, 4, False),
    ("safavid", "Tiflis",     44.78, 41.72, "mountains", False, 3, 3, False),
    ("safavid", "Baku",       49.87, 40.41, "plains", False, 3, 3, False),
    ("safavid", "Mazandaran", 53.06, 36.56, "forest", False, 3, 3, False),
    ("safavid", "Kermanshah", 47.07, 34.31, "mountains", False, 3, 3, False),
    ("safavid", "Shiraz",     52.53, 29.59, "hills", False, 4, 3, False),
    ("safavid", "Yazd",       54.36, 31.90, "desert", False, 3, 2, False),
    ("safavid", "Kerman",     57.08, 30.28, "desert", False, 3, 2, False),
    ("safavid", "Mashhad",    59.61, 36.29, "hills", False, 4, 3, False),

    # --- Cairo Sultanate / Mamluk (12) ---
    ("mamluk", "Cairo",      31.24, 30.04, "urban", True, 7, 5, True),
    ("mamluk", "Damascus",   36.29, 33.51, "desert", True, 5, 4, False),
    ("mamluk", "Alexandria", 29.92, 31.20, "plains", True, 5, 4, False),
    ("mamluk", "Jeddah",     39.19, 21.49, "desert", True, 4, 3, False),
    ("mamluk", "Tripoli",    13.19, 32.89, "desert", False, 3, 2, False),
    ("mamluk", "Benghazi",   20.07, 32.12, "desert", False, 2, 2, False),
    ("mamluk", "Aswan",      32.90, 24.09, "desert", False, 2, 2, False),
    ("mamluk", "Jerusalem",  35.21, 31.77, "hills", False, 4, 3, False),
    ("mamluk", "Baghdad",    44.37, 33.31, "plains", False, 5, 4, False),
    ("mamluk", "Medina",     39.61, 24.47, "desert", False, 3, 3, False),
    ("mamluk", "Mecca",      39.83, 21.39, "desert", False, 4, 3, False),
    ("mamluk", "Aden",       45.02, 12.79, "desert", False, 4, 2, False),

    # --- Mughal Empire (13) ---
    ("mughal", "Delhi",     77.21, 28.61, "urban", True, 7, 6, True),
    ("mughal", "Agra",      78.01, 27.18, "plains", True, 5, 5, False),
    ("mughal", "Kabul",     69.21, 34.56, "mountains", True, 4, 4, False),
    ("mughal", "Lahore",    74.36, 31.52, "plains", True, 5, 5, False),
    ("mughal", "Panipat",   76.97, 29.39, "plains", True, 4, 4, False),
    ("mughal", "Kandahar",  65.74, 31.63, "hills", False, 3, 3, False),
    ("mughal", "Peshawar",  71.52, 34.01, "mountains", False, 3, 4, False),
    ("mughal", "Kashmir",   74.80, 34.08, "mountains", False, 3, 3, False),
    ("mughal", "Multan",    71.52, 30.16, "plains", False, 4, 4, False),
    ("mughal", "Lucknow",   80.95, 26.85, "plains", False, 4, 4, False),
    ("mughal", "Allahabad", 81.85, 25.44, "plains", False, 4, 4, False),
    ("mughal", "Patna",     85.14, 25.59, "plains", False, 4, 4, False),
    ("mughal", "Gaur",      88.14, 24.87, "marsh", False, 5, 4, False),

    # --- Rajput Confederacy (8) ---
    ("rajput", "Chittor",   74.63, 24.89, "hills", True, 5, 4, True),
    ("rajput", "Jaipur",    75.79, 26.91, "desert", True, 4, 4, False),
    ("rajput", "Jodhpur",   73.02, 26.24, "desert", True, 4, 3, False),
    ("rajput", "Mewar",     73.71, 24.59, "hills", True, 4, 3, False),
    ("rajput", "Jaisalmer", 70.91, 26.92, "desert", False, 2, 2, False),
    ("rajput", "Thatta",    67.92, 24.75, "marsh", False, 3, 3, False),
    ("rajput", "Ahmedabad", 72.57, 23.02, "plains", False, 5, 4, False),
    ("rajput", "Ujjain",    75.78, 23.18, "plains", False, 4, 3, False),

    # --- Deccan Sultanates (7) ---
    ("deccan", "Bijapur",    75.71, 16.83, "hills", True, 5, 4, True),
    ("deccan", "Golconda",   78.40, 17.38, "hills", True, 5, 4, False),
    ("deccan", "Ahmadnagar", 74.74, 19.09, "hills", True, 4, 4, False),
    ("deccan", "Bidar",      77.52, 17.91, "hills", True, 4, 3, False),
    ("deccan", "Berar",      77.78, 20.93, "forest", False, 3, 3, False),
    ("deccan", "Khandesh",   75.56, 21.01, "plains", False, 3, 3, False),
    ("deccan", "Cuttack",    85.88, 20.46, "marsh", False, 4, 3, False),

    # --- Vijayanagara Empire (6) ---
    ("vijayanagara", "Hampi",        76.46, 15.33, "urban", True, 6, 5, True),
    ("vijayanagara", "Madurai",      78.12,  9.93, "plains", True, 4, 4, False),
    ("vijayanagara", "Calicut",      75.78, 11.26, "forest", True, 5, 3, False),
    ("vijayanagara", "Masulipatnam", 81.14, 16.19, "plains", True, 4, 3, False),
    ("vijayanagara", "Mysore",       76.64, 12.30, "hills", False, 4, 4, False),
    ("vijayanagara", "Tanjore",      79.14, 10.79, "plains", False, 4, 3, False),

    # --- Estado da India / Portugal (6) ---
    ("portugal", "Goa",     73.83, 15.50, "plains", True, 5, 3, True),
    ("portugal", "Hormuz",  56.45, 27.08, "desert", True, 4, 2, False),
    ("portugal", "Diu",     70.98, 20.71, "plains", True, 4, 2, False),
    ("portugal", "Muscat",  58.54, 23.59, "desert", True, 4, 2, False),
    ("portugal", "Dhofar",  54.09, 17.02, "desert", False, 3, 2, False),
    ("portugal", "Colombo", 79.86,  6.93, "forest", True, 4, 2, False),
]

assert len(LAND_SEEDS) == 100, f"Expected 100 land seeds, got {len(LAND_SEEDS)}"

# 24 real navigable sea zones (id = 101..124).
SEA_SEEDS = [
    ("Western Mediterranean", 10.5, 38.8, "sea"),
    ("Tyrrhenian Sea",        12.5, 40.0, "sea"),
    ("Adriatic Sea",          15.5, 43.2, "sea"),
    ("Ionian Sea",            18.5, 37.5, "sea"),
    ("Aegean Sea",            25.3, 38.5, "sea"),
    ("Levantine Sea",         30.5, 33.8, "sea"),
    ("Western Black Sea",     31.0, 43.5, "sea"),
    ("Eastern Black Sea",     37.5, 43.0, "sea"),
    ("Northern Red Sea",      35.5, 25.0, "sea"),
    ("Southern Red Sea",      40.5, 16.5, "sea"),
    ("Gulf of Aden",          47.5, 12.2, "sea"),
    ("Persian Gulf",          51.2, 26.8, "sea"),
    ("Strait of Hormuz",      56.6, 26.5, "strait"),
    ("Gulf of Oman",          59.5, 24.4, "sea"),
    ("North Arabian Sea",     65.5, 22.0, "sea"),
    ("West Arabian Sea",      57.5, 15.0, "sea"),
    ("Central Arabian Sea",   65.5, 14.5, "sea"),
    ("Malabar Sea",           72.5, 13.5, "sea"),
    ("Laccadive Sea",         75.2,  8.5, "sea"),
    ("South Indian Ocean",    78.5,  6.0, "sea"),
    ("Coromandel Sea",        82.2, 11.5, "sea"),
    ("West Bay of Bengal",    84.0, 16.5, "sea"),
    ("North Bay of Bengal",   88.5, 19.5, "sea"),
    ("East Bay of Bengal",    89.5, 13.0, "sea"),
]

assert len(SEA_SEEDS) == 24, f"Expected 24 sea seeds, got {len(SEA_SEEDS)}"

# Historic straits & sea portages for full connectivity.
EXTRA_SEA_LINKS = [
    (106, 109),  # Levantine Sea <-> Northern Red Sea (Suez portage)
    (101, 102),  # W Med <-> Tyrrhenian
    (102, 104),  # Tyrrhenian <-> Ionian
    (103, 104),  # Adriatic <-> Ionian
    (104, 105),  # Ionian <-> Aegean
    (105, 106),  # Aegean <-> Levantine
    (105, 107),  # Aegean <-> W Black Sea (Bosphorus/Dardanelles)
    (107, 108),  # W Black Sea <-> E Black Sea
    (109, 110),  # N Red Sea <-> S Red Sea
    (110, 111),  # S Red Sea <-> Gulf of Aden
    (111, 116),  # Gulf of Aden <-> W Arabian Sea
    (112, 113),  # Persian Gulf <-> Strait of Hormuz
    (113, 114),  # Strait of Hormuz <-> Gulf of Oman
    (114, 115),  # Gulf of Oman <-> N Arabian Sea
    (115, 116),  # N <-> W Arabian Sea
    (115, 117),  # N <-> Central Arabian Sea
    (116, 117),  # W <-> Central Arabian Sea
    (117, 118),  # Central Arabian Sea <-> Malabar Sea
    (118, 119),  # Malabar Sea <-> Laccadive Sea
    (119, 120),  # Laccadive Sea <-> South Indian Ocean
    (120, 121),  # South Indian Ocean <-> Coromandel Sea
    (121, 122),  # Coromandel Sea <-> West Bay of Bengal
    (122, 123),  # West <-> North Bay of Bengal
    (122, 124),  # West <-> East Bay of Bengal
    (123, 124),  # North <-> East Bay of Bengal
]

EXTRA_LAND_STRAITS = [
    ("Constantinople", "Bursa"),     # Bosphorus
    ("Edirne", "Smyrna"),            # Dardanelles
    ("Naples", "Sicily"),            # Strait of Messina
    ("Madurai", "Colombo"),          # Palk Strait
    ("Hormuz", "Muscat"),            # Strait of Hormuz
    ("Athens", "Candia"),            # Cretan Sea crossing
    ("Aleppo", "Cyprus"),            # Cyprus crossing
]

# Real mountain range ridge centers (lon, lat, rx, ry, height) for topographic relief.
MOUNTAIN_RIDGES = [
    # Alps
    (11.5, 46.8, 5.5, 1.3, 0.95),
    # Carpathians
    (22.5, 47.0, 4.5, 2.2, 0.72),
    # Dinaric / Balkans
    (18.5, 43.2, 4.5, 1.8, 0.65),
    (23.5, 41.8, 3.0, 1.4, 0.62),
    # Apennines
    (13.2, 42.5, 2.2, 3.2, 0.58),
    # Pontic & Taurus (Anatolia)
    (34.5, 40.9, 6.5, 1.0, 0.72),
    (33.5, 37.2, 6.0, 1.0, 0.74),
    (41.5, 39.6, 4.0, 2.0, 0.85),
    # Caucasus
    (44.5, 42.5, 5.0, 1.2, 0.96),
    # Elburz & Zagros (Persia)
    (52.0, 36.2, 4.5, 0.9, 0.84),
    (49.0, 32.8, 5.0, 2.8, 0.82),
    (55.0, 29.0, 4.5, 1.6, 0.70),
    # Yemen / Hijaz Highlands
    (42.5, 16.5, 2.2, 4.5, 0.68),
    # Hindu Kush & Pamirs & Karakoram
    (69.5, 35.8, 5.5, 2.0, 1.00),
    (74.8, 35.2, 4.0, 2.0, 1.00),
    # Himalayas
    (80.0, 30.2, 7.5, 1.8, 1.00),
    (87.0, 28.0, 6.0, 1.6, 1.00),
    # Western & Eastern Ghats + Deccan Plateau
    (74.2, 16.0, 1.3, 6.0, 0.62),
    (79.5, 14.5, 1.6, 5.0, 0.48),
    (77.0, 17.5, 3.5, 3.5, 0.35),
    # Central Highlands (Vindhya / Aravalli)
    (74.5, 25.0, 2.8, 2.2, 0.45),
    (78.5, 22.8, 4.0, 1.1, 0.45),
]


def ensure_ne_geojson():
    if NE_CACHE.exists() and NE_CACHE.stat().st_size > 100000:
        print(f"[OK] Using cached Natural Earth file: {NE_CACHE}")
        return
    print(f"Downloading {NE_URL} ...")
    req = urllib.request.Request(NE_URL, headers={"User-Agent": "SovereignFrontMapBuilder/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        NE_CACHE.write_bytes(resp.read())
    print(f"[OK] Cached {NE_CACHE.stat().st_size} bytes")


def ring_intersects_bounds(ring) -> bool:
    for lon, lat in ring:
        if LON_MIN - 4 <= lon <= LON_MAX + 4 and LAT_MIN - 4 <= lat <= LAT_MAX + 4:
            return True
    return False


def rasterize_land_mask(w: int, h: int) -> Image.Image:
    """Rasterize Natural Earth 50m land polygons (with holes like Caspian Sea) at (w, h)."""
    gj = json.loads(NE_CACHE.read_text(encoding="utf-8"))
    mask = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask)

    for feat in gj.get("features", []):
        geom = feat.get("geometry", {})
        gtype = geom.get("type", "")
        coords = geom.get("coordinates", [])
        polys = [coords] if gtype == "Polygon" else (coords if gtype == "MultiPolygon" else [])
        for poly in polys:
            if not poly:
                continue
            outer = poly[0]
            if not ring_intersects_bounds(outer):
                # Quick bbox check for very large Eurasian polygon
                lons = [p[0] for p in outer]
                lats = [p[1] for p in outer]
                if max(lons) < LON_MIN or min(lons) > LON_MAX or max(lats) < LAT_MIN or min(lats) > LAT_MAX:
                    continue
            pts_out = [lonlat_to_xy(p[0], p[1], w, h) for p in outer]
            if len(pts_out) >= 3:
                draw.polygon(pts_out, fill=255)
            # Punch interior holes (e.g. Caspian Sea, inland lakes)
            for hole in poly[1:]:
                pts_hole = [lonlat_to_xy(p[0], p[1], w, h) for p in hole]
                if len(pts_hole) >= 3:
                    draw.polygon(pts_hole, fill=0)
    return mask


def build_base_classification(land_mask: Image.Image):
    """
    Build coarse classification grid (CW x CH):
      0 = 20px outer frame / Caspian inland sea / tiny unreachable lakes
      1 = playable land (all real Natural Earth 50m land inside frame)
      2 = playable ocean
    """
    w, h = land_mask.size
    px = land_mask.load()
    fp = int(FRAME_PX * (w / MAP_W))
    cls = [[2] * w for _ in range(h)]

    for y in range(h):
        for x in range(w):
            if x < fp or x >= w - fp or y < fp or y >= h - fp:
                cls[y][x] = 0
                continue
            lon, lat = xy_to_lonlat(x, y, w, h)
            if px[x, y] > 127:
                cls[y][x] = 1
            else:
                # Caspian Sea basin -> id=0 (impassable inland water)
                if 46.2 <= lon <= 55.2 and 36.2 <= lat <= 47.6:
                    cls[y][x] = 0
                else:
                    cls[y][x] = 2

    # Convert tiny isolated water pockets (lakes) not connected to main Mediterranean/Indian Ocean to 0.
    visited = bytearray(w * h)
    ocean_anchor = lonlat_to_xy(65.5, 14.5, w, h)
    med_anchor = lonlat_to_xy(18.5, 37.5, w, h)
    bs_anchor = lonlat_to_xy(33.0, 43.2, w, h)
    red_anchor = lonlat_to_xy(38.0, 20.0, w, h)
    pg_anchor = lonlat_to_xy(51.5, 26.8, w, h)
    anchors = [ocean_anchor, med_anchor, bs_anchor, red_anchor, pg_anchor]
    q = collections.deque()
    for ax, ay in anchors:
        ix, iy = int(ax), int(ay)
        if 0 <= ix < w and 0 <= iy < h and cls[iy][ix] == 2:
            idx = iy * w + ix
            if not visited[idx]:
                visited[idx] = 1
                q.append((ix, iy))
    while q:
        cx, cy = q.popleft()
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < w and 0 <= ny < h and cls[ny][nx] == 2:
                nidx = ny * w + nx
                if not visited[nidx]:
                    visited[nidx] = 1
                    q.append((nx, ny))
    for y in range(h):
        row = cls[y]
        off = y * w
        for x in range(w):
            if row[x] == 2 and not visited[off + x]:
                row[x] = 0

    # Remove tiny stray land specks (< 20 px at coarse scale).
    lvis = bytearray(w * h)
    for y in range(h):
        for x in range(w):
            if cls[y][x] == 1 and not lvis[y * w + x]:
                comp = []
                lq = collections.deque([(x, y)])
                lvis[y * w + x] = 1
                while lq:
                    cx, cy = lq.popleft()
                    comp.append((cx, cy))
                    for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
                        if 0 <= nx < w and 0 <= ny < h and cls[ny][nx] == 1:
                            nidx = ny * w + nx
                            if not lvis[nidx]:
                                lvis[nidx] = 1
                                lq.append((nx, ny))
                if len(comp) < 20:
                    for cx, cy in comp:
                        cls[cy][cx] = 2

    return cls


def snap_to_class(cls, w, h, tx, ty, target_val, used_set):
    tx = max(0, min(w - 1, int(round(tx))))
    ty = max(0, min(h - 1, int(round(ty))))
    if cls[ty][tx] == target_val and (tx, ty) not in used_set:
        return tx, ty
    q = collections.deque([(tx, ty)])
    seen = {(tx, ty)}
    while q:
        cx, cy = q.popleft()
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in seen:
                if cls[ny][nx] == target_val and (nx, ny) not in used_set:
                    return nx, ny
                seen.add((nx, ny))
                q.append((nx, ny))
    raise RuntimeError(f"Could not snap seed ({tx},{ty}) to class {target_val}")


def build_fbm_grid(cw: int, ch: int, seed: int):
    """Deterministic 4-octave value fBm noise in [0.0, 1.0] via BICUBIC upscaled random grids."""
    rng = random.Random(seed)
    octaves = [
        (32, 16, 0.45),
        (64, 32, 0.28),
        (128, 64, 0.17),
        (256, 128, 0.10),
    ]
    acc = [[0.0] * cw for _ in range(ch)]
    for ow, oh, weight in octaves:
        img = Image.new("L", (ow, oh))
        data = [rng.randint(0, 255) for _ in range(ow * oh)]
        img.putdata(data)
        up = img.resize((cw, ch), resample=Image.BICUBIC)
        px = up.load()
        inv = weight / 255.0
        for y in range(ch):
            row = acc[y]
            for x in range(cw):
                row[x] += px[x, y] * inv
    return acc


def build_coarse_distance_and_elevation(cls_c, cw: int, ch: int, relief_fbm, warp_fbm):
    """Compute coastal distance field and fBm-warped organic mountain elevation field."""
    dist_c = [[999] * cw for _ in range(ch)]
    q = collections.deque()
    for y in range(ch):
        for x in range(cw):
            c = cls_c[y][x]
            if c == 1 or c == 2:
                other = 2 if c == 1 else 1
                for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                    if 0 <= nx < cw and 0 <= ny < ch and cls_c[ny][nx] == other:
                        dist_c[y][x] = 0
                        q.append((x, y))
                        break
    while q:
        cx, cy = q.popleft()
        nd = dist_c[cy][cx] + 1
        if nd > 60:
            continue
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < cw and 0 <= ny < ch and cls_c[ny][nx] == cls_c[cy][cx] and dist_c[ny][nx] > nd:
                dist_c[ny][nx] = nd
                q.append((nx, ny))

    elev_c = [[0.0] * cw for _ in range(ch)]
    for y in range(ch):
        r_row = relief_fbm[y]
        w_row = warp_fbm[y]
        for x in range(cw):
            if cls_c[y][x] != 1:
                continue
            lon, lat = xy_to_lonlat(x, y, cw, ch)
            rf = r_row[x]
            wf = w_row[x]
            # Organic domain warp so mountain ranges never look like smooth ellipses.
            wlon = lon + (wf - 0.5) * 3.0
            wlat = lat + (rf - 0.5) * 2.0
            e = min(0.24, dist_c[y][x] * 0.010)
            ridge_mod = 0.50 + 0.90 * rf
            for mlon, mlat, rx, ry, mh in MOUNTAIN_RIDGES:
                dx = (wlon - mlon) / rx
                dy = (wlat - mlat) / ry
                d2 = dx * dx + dy * dy
                if d2 < 4.5:
                    e = max(e, mh * math.exp(-d2 * 0.90) * ridge_mod)
            e += (rf - 0.5) * 0.24
            elev_c[y][x] = max(0.0, min(1.35, e))

    return dist_c, elev_c


def partition_dijkstra(cls, w, h, seeds, target_val, start_id, warp_fbm, elev_c=None, seed_mults=None):
    """Deterministic weighted Dijkstra partitioning for organic borders and coastal enclaves."""
    ids = [[0] * w for _ in range(h)]
    best_cost = [[1e18] * w for _ in range(h)]
    heap = []
    used = set()
    snapped = []

    for i, (lon, lat) in enumerate(seeds):
        tx, ty = lonlat_to_xy(lon, lat, w, h)
        sx, sy = snap_to_class(cls, w, h, tx, ty, target_val, used)
        used.add((sx, sy))
        pid = start_id + i
        mult = seed_mults[i] if seed_mults is not None else 1.0
        best_cost[sy][sx] = 0.0
        snapped.append((pid, sx, sy))
        heapq.heappush(heap, (0.0, pid, sx, sy, mult))

    while heap:
        cost, pid, cx, cy, mult = heapq.heappop(heap)
        if ids[cy][cx] != 0:
            continue
        ids[cy][cx] = pid
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < w and 0 <= ny < h and cls[ny][nx] == target_val and ids[ny][nx] == 0:
                if target_val == 1 and elev_c is not None:
                    step = (1.0 + 0.65 * warp_fbm[ny][nx] + 0.55 * elev_c[ny][nx]) * mult
                else:
                    step = (1.0 + 0.15 * warp_fbm[ny][nx]) * mult
                nc = cost + step
                if nc < best_cost[ny][nx]:
                    best_cost[ny][nx] = nc
                    heapq.heappush(heap, (nc, pid, nx, ny, mult))

    # Assign any unreached islands (e.g., Sardinia/Corsica/Socotra) to nearest seed.
    if target_val == 1:
        for y in range(h):
            row_c = cls[y]
            row_i = ids[y]
            for x in range(w):
                if row_c[x] == 1 and row_i[x] == 0:
                    best_pid = start_id
                    best_d2 = 1e18
                    for pid, sx, sy in snapped:
                        d2 = (x - sx) * (x - sx) + (y - sy) * (y - sy)
                        if d2 < best_d2:
                            best_d2 = d2
                            best_pid = pid
                    row_i[x] = best_pid
    return ids


def build_relief_image(w: int, h: int, cls_c, cw: int, ch: int, dist_c, elev_c, relief_fbm) -> Image.Image:
    """Build smooth topographic hillshade (land) + bathymetry (ocean) at full 2048x1024."""
    shade_img = Image.new("L", (cw, ch), 36)
    spx = shade_img.load()
    for y in range(ch):
        rf_row = relief_fbm[y]
        for x in range(cw):
            c = cls_c[y][x]
            if c == 0:
                spx[x, y] = 36
            elif c == 2:
                d = min(1.0, dist_c[y][x] / 36.0)
                n = (rf_row[x] - 0.5) * 0.08
                val = 0.78 - 0.48 * (d ** 0.75) + n
                spx[x, y] = int(max(45, min(215, val * 255.0)))
            else:
                el = elev_c[y][x]
                ex = elev_c[y][min(cw - 1, x + 1)] - elev_c[y][max(0, x - 1)]
                ey = elev_c[min(ch - 1, y + 1)][x] - elev_c[max(0, y - 1)][x]
                # NW directional sun lighting
                slope = (-ex * 3.1 - ey * 3.1)
                val = 0.62 + slope * 0.58 + (el - 0.25) * 0.18
                spx[x, y] = int(max(88, min(244, val * 255.0)))

    shade_smooth = shade_img.filter(ImageFilter.GaussianBlur(radius=0.7))
    shade_full = shade_smooth.resize((w, h), resample=Image.BILINEAR)
    return shade_full.convert("RGB")


def compute_interior_centroids(ids_c, cw: int, ch: int, total_ids: int):
    """Find deepest interior pixel inside each province's largest connected component."""
    by_id = collections.defaultdict(list)
    for y in range(ch):
        row = ids_c[y]
        for x in range(cw):
            pid = row[x]
            if 1 <= pid <= total_ids:
                by_id[pid].append((x, y))

    centroids = {}
    for pid in range(1, total_ids + 1):
        pixels = by_id.get(pid, [])
        if not pixels:
            raise RuntimeError(f"Province {pid} has 0 coarse pixels!")
        pix_set = set(pixels)
        # Largest connected component
        seen = set()
        best_comp = []
        for p in pixels:
            if p in seen:
                continue
            comp = []
            q = collections.deque([p])
            seen.add(p)
            while q:
                cx, cy = q.popleft()
                comp.append((cx, cy))
                for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
                    if (nx, ny) in pix_set and (nx, ny) not in seen:
                        seen.add((nx, ny))
                        q.append((nx, ny))
            if len(comp) > len(best_comp):
                best_comp = comp

        comp_set = set(best_comp)
        # Multi-source BFS from boundary pixels to find deepest interior pixel.
        dist = {}
        bq = collections.deque()
        for cx, cy in best_comp:
            for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
                if (nx, ny) not in comp_set:
                    dist[(cx, cy)] = 0
                    bq.append((cx, cy))
                    break
        if not bq:
            best_p = best_comp[len(best_comp) // 2]
        else:
            max_d = -1
            best_p = best_comp[0]
            while bq:
                cx, cy = bq.popleft()
                cd = dist[(cx, cy)]
                if cd > max_d:
                    max_d = cd
                    best_p = (cx, cy)
                for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
                    if (nx, ny) in comp_set and (nx, ny) not in dist:
                        dist[(nx, ny)] = cd + 1
                        bq.append((nx, ny))
        # Map coarse center to full 2048x1024 pixel center.
        centroids[pid] = (best_p[0] * SCALE + SCALE * 0.5, best_p[1] * SCALE + SCALE * 0.5)
    return centroids


def main():
    ensure_ne_geojson()
    print("Rasterizing Natural Earth 50m coastlines at 1024x512 -> 2048x1024...")
    land_c = rasterize_land_mask(CW, CH)
    cls_c = build_base_classification(land_c)

    print("Generating seeded 4-octave fBm fields & warped mountain elevation...")
    relief_fbm = build_fbm_grid(CW, CH, seed=1526)
    warp_fbm = build_fbm_grid(CW, CH, seed=1527)
    dist_c, elev_c = build_coarse_distance_and_elevation(cls_c, CW, CH, relief_fbm, warp_fbm)

    print("Partitioning 100 real-world land provinces (weighted Dijkstra)...")
    land_coords = [(s[2], s[3]) for s in LAND_SEEDS]
    land_mults = [
        2.6 if (s[0] == "portugal" and s[1] != "Colombo") else 1.0
        for s in LAND_SEEDS
    ]
    land_ids_c = partition_dijkstra(cls_c, CW, CH, land_coords, 1, 1, warp_fbm, elev_c=elev_c, seed_mults=land_mults)

    print("Partitioning 24 real-world sea zones (weighted Dijkstra)...")
    sea_coords = [(s[1], s[2]) for s in SEA_SEEDS]
    sea_ids_c = partition_dijkstra(cls_c, CW, CH, sea_coords, 2, 101, warp_fbm)

    ids_c = [[0] * CW for _ in range(CH)]
    for y in range(CH):
        for x in range(CW):
            if land_ids_c[y][x] > 0:
                ids_c[y][x] = land_ids_c[y][x]
            elif sea_ids_c[y][x] > 0:
                ids_c[y][x] = sea_ids_c[y][x]

    # Verify all 124 IDs exist on the map.
    present = set()
    for y in range(CH):
        present.update(ids_c[y])
    missing = [pid for pid in range(1, 125) if pid not in present]
    if missing:
        raise RuntimeError(f"Missing province/sea IDs: {missing}")

    # Upsample coarse IDs to full 2048x1024 with NEAREST to keep crisp ID values.
    id_img_c = Image.new("RGBA", (CW, CH), (0, 0, 0, 255))
    cpx = id_img_c.load()
    for y in range(CH):
        for x in range(CW):
            pid = ids_c[y][x]
            cpx[x, y] = (pid & 255, (pid >> 8) & 255, 0, 255)
    id_img_full = id_img_c.resize((MAP_W, MAP_H), resample=Image.NEAREST)

    # Extract symmetric adjacency from coarse grid.
    adj = collections.defaultdict(set)
    for y in range(CH):
        row = ids_c[y]
        for x in range(CW):
            a = row[x]
            if a == 0:
                continue
            if x + 1 < CW:
                b = row[x + 1]
                if b != 0 and b != a:
                    adj[a].add(b)
                    adj[b].add(a)
            if y + 1 < CH:
                b = ids_c[y + 1][x]
                if b != 0 and b != a:
                    adj[a].add(b)
                    adj[b].add(a)

    for a, b in EXTRA_SEA_LINKS:
        adj[a].add(b)
        adj[b].add(a)

    name_to_id = {s[1]: i + 1 for i, s in enumerate(LAND_SEEDS)}
    for na, nb in EXTRA_LAND_STRAITS:
        ia, ib = name_to_id[na], name_to_id[nb]
        adj[ia].add(ib)
        adj[ib].add(ia)

    # Verify all 24 sea zones form 1 connected component.
    s_vis = {101}
    sq = collections.deque([101])
    while sq:
        cur = sq.popleft()
        for nb in adj[cur]:
            if 101 <= nb <= 124 and nb not in s_vis:
                s_vis.add(nb)
                sq.append(nb)
    if len(s_vis) != 24:
        raise RuntimeError(f"Sea graph disconnected! Reached {len(s_vis)}/24: {sorted(s_vis)}")

    # Compute interior centroids & verify every centroid decodes back to its ID.
    print("Computing interior centroids & verifying pixel ownership...")
    centroids = compute_interior_centroids(ids_c, CW, CH, 124)
    fpx = id_img_full.load()
    for pid in range(1, 125):
        cx, cy = centroids[pid]
        r, g, _, _ = fpx[int(cx), int(cy)]
        dec = r + (g << 8)
        if dec != pid:
            raise RuntimeError(f"Centroid mismatch for ID {pid} at ({cx},{cy}): decoded {dec}")

    # Build relief_map.png
    print("Synthesizing real-world topographic relief & bathymetry (2048x1024)...")
    relief_img = build_relief_image(MAP_W, MAP_H, cls_c, CW, CH, dist_c, elev_c, relief_fbm)

    # Build provinces.json
    provinces_out = []
    by_nation = collections.defaultdict(list)
    cap_by_nation = {}

    for i, (nat_id, pname, lon, lat, terrain, is_vp, tax, mp, is_cap) in enumerate(LAND_SEEDS):
        pid = i + 1
        by_nation[nat_id].append(pid)
        if is_cap:
            cap_by_nation[nat_id] = pid
        nbs = sorted(adj[pid])
        adj_sea = [n for n in nbs if 101 <= n <= 124]
        cx, cy = centroids[pid]
        supply = 14 + tax + (2 if len(adj_sea) > 0 else 0)
        if terrain == "mountains":
            supply -= 2
        elif terrain == "desert":
            supply -= 3
        elif terrain == "urban":
            supply += 4
        provinces_out.append({
            "id": pid,
            "name": pname,
            "is_sea": False,
            "is_coastal": len(adj_sea) > 0,
            "is_vp": bool(is_vp),
            "terrain": terrain,
            "base_tax": tax,
            "base_manpower": mp,
            "supply_limit": max(8, supply),
            "center_x": round(cx, 1),
            "center_y": round(cy, 1),
            "neighbors": nbs,
            "adjacent_sea_zones": adj_sea,
        })

    for j, (sname, lon, lat, sterrain) in enumerate(SEA_SEEDS):
        pid = 101 + j
        nbs = sorted(adj[pid])
        cx, cy = centroids[pid]
        provinces_out.append({
            "id": pid,
            "name": sname,
            "is_sea": True,
            "is_coastal": False,
            "is_vp": False,
            "terrain": sterrain,
            "base_tax": 0,
            "base_manpower": 0,
            "supply_limit": 0,
            "center_x": round(cx, 1),
            "center_y": round(cy, 1),
            "neighbors": nbs,
            "adjacent_sea_zones": [],
        })

    prov_doc = {
        "schema_version": "1.0.0",
        "map_width": MAP_W,
        "map_height": MAP_H,
        "land_count": 100,
        "sea_count": 24,
        "provinces": provinces_out,
    }

    # Verify every land province has at least one neighbor.
    for p in provinces_out:
        if not p["neighbors"]:
            raise RuntimeError(f"Isolated province: {p['id']} ({p['name']})")

    # Write outputs to BOTH res://scenarios/gunpowder_empires_1526 and user://mods/gunpowder_empires_1526.
    for out_dir in (RES_OUT, USER_OUT):
        out_dir.mkdir(parents=True, exist_ok=True)
        id_img_full.save(out_dir / "provinces_id.png", format="PNG")
        relief_img.save(out_dir / "relief_map.png", format="PNG")
        (out_dir / "provinces.json").write_text(
            json.dumps(prov_doc, indent="\t", sort_keys=True) + "\n", encoding="utf-8"
        )
        scen_path = out_dir / "scenario.json"
        if scen_path.exists():
            scen_doc = json.loads(scen_path.read_text(encoding="utf-8"))
            for n in scen_doc.get("nations", []):
                nid = n.get("id", "")
                if nid in by_nation:
                    n["starting_provinces"] = sorted(by_nation[nid])
                    n["capital_id"] = cap_by_nation[nid]
            scen_path.write_text(
                json.dumps(scen_doc, indent="\t", sort_keys=True) + "\n", encoding="utf-8"
            )
        print(f"[OK] Wrote real-world map assets to {out_dir}")

    print(f"Summary: 100 land provinces, 24 connected sea zones, {sum(len(v) for v in by_nation.values())} owned.")
    for nid, plist in sorted(by_nation.items()):
        cap_name = LAND_SEEDS[cap_by_nation[nid] - 1][1]
        print(f"  {nid:14s}: {len(plist):2d} provinces | Capital: {cap_name} (#{cap_by_nation[nid]})")
    # Diagnostic full-map composite for visual inspection across the entire theater.
    nat_colors = {
        "ottoman": (184, 41, 47),
        "habsburg": (212, 175, 55),
        "venice": (31, 138, 156),
        "safavid": (46, 125, 79),
        "mamluk": (199, 138, 50),
        "mughal": (27, 107, 83),
        "rajput": (217, 104, 43),
        "deccan": (110, 63, 143),
        "vijayanagara": (184, 90, 58),
        "portugal": (43, 91, 168),
    }
    pid_to_nat = {i + 1: s[0] for i, s in enumerate(LAND_SEEDS)}
    rel_c = relief_img.resize((CW, CH), resample=Image.BILINEAR).load()
    comp = Image.new("RGB", (CW, CH), (16, 22, 30))
    comp_px = comp.load()
    for y in range(CH):
        for x in range(CW):
            pid = ids_c[y][x]
            sh = rel_c[x, y][0] / 255.0
            if pid == 0:
                comp_px[x, y] = (18, 22, 29)
            elif pid >= 101:
                bathy = 0.62 + 0.62 * sh
                comp_px[x, y] = (
                    int(min(255, 24 * bathy)),
                    int(min(255, 50 * bathy)),
                    int(min(255, 76 * bathy)),
                )
            else:
                r0, g0, b0 = nat_colors.get(pid_to_nat.get(pid, ""), (120, 120, 120))
                shade = 0.62 + 0.54 * sh
                is_border = False
                is_nat_border = False
                my_nat = pid_to_nat.get(pid, "")
                for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                    if 0 <= nx < CW and 0 <= ny < CH:
                        npid = ids_c[ny][nx]
                        if npid != pid:
                            is_border = True
                            if npid >= 1 and npid <= 100 and pid_to_nat.get(npid, "") != my_nat:
                                is_nat_border = True
                if is_nat_border:
                    comp_px[x, y] = (20, 16, 14)
                elif is_border:
                    comp_px[x, y] = (int(r0 * shade * 0.58), int(g0 * shade * 0.58), int(b0 * shade * 0.58))
                else:
                    comp_px[x, y] = (int(min(255, r0 * shade)), int(min(255, g0 * shade)), int(min(255, b0 * shade)))
    comp.resize((1280, 640), resample=Image.BILINEAR).save("/tmp/gunpowder_realmap_extent.png", format="PNG")
    print("[OK] Wrote diagnostic full-theater preview to /tmp/gunpowder_realmap_extent.png")
    print("REAL_MAP_BUILD_OK")


if __name__ == "__main__":
    main()
