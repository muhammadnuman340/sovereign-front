#!/usr/bin/env python3
"""
Deterministic Natural Earth 50m real-world theater generator for Sovereign Front:
  1) europe_1936     — "Storm Over Europe: 1936"
  2) east_asia_1860  — "Dragon & Chrysanthemum: 1860"

Reuses the proven 2048x1024 RGBA8 provinces_id.png + 4-octave fBm hillshade relief_map.png
+ weighted Dijkstra border partitioning pipeline.
"""

import collections
import heapq
import json
import math
import random
import urllib.request
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

NE_URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_50m_land.geojson"
NE_CACHE = Path("/tmp/ne_50m_land.geojson")
REPO_ROOT = Path("/home/antigravity")

MAP_W = 2048
MAP_H = 1024
FRAME_PX = 20
SCALE = 2
CW = MAP_W // SCALE  # 1024
CH = MAP_H // SCALE  # 512


def ensure_ne_geojson():
    if NE_CACHE.exists() and NE_CACHE.stat().st_size > 100000:
        print(f"[OK] Using cached Natural Earth file: {NE_CACHE}")
        return
    print(f"Downloading {NE_URL} ...")
    req = urllib.request.Request(NE_URL, headers={"User-Agent": "SovereignFrontMapBuilder/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        NE_CACHE.write_bytes(resp.read())
    print(f"[OK] Cached {NE_CACHE.stat().st_size} bytes")


def make_projector(bounds):
    lon_min, lon_max, lat_min, lat_max = bounds

    def lonlat_to_xy(lon: float, lat: float, w: int = MAP_W, h: int = MAP_H):
        fp = FRAME_PX * (w / MAP_W)
        x = fp + (lon - lon_min) / (lon_max - lon_min) * (w - 2 * fp)
        y = fp + (lat_max - lat) / (lat_max - lat_min) * (h - 2 * fp)
        return x, y

    def xy_to_lonlat(x: float, y: float, w: int = MAP_W, h: int = MAP_H):
        fp = FRAME_PX * (w / MAP_W)
        lon = lon_min + (x - fp) / (w - 2 * fp) * (lon_max - lon_min)
        lat = lat_max - (y - fp) / (h - 2 * fp) * (lat_max - lat_min)
        return lon, lat

    return lonlat_to_xy, xy_to_lonlat


def rasterize_land_mask(gj, bounds, w: int, h: int, lonlat_to_xy) -> Image.Image:
    lon_min, lon_max, lat_min, lat_max = bounds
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
            lons = [p[0] for p in outer]
            lats = [p[1] for p in outer]
            if max(lons) < lon_min - 4 or min(lons) > lon_max + 4 or max(lats) < lat_min - 4 or min(lats) > lat_max + 4:
                continue
            pts_out = [lonlat_to_xy(p[0], p[1], w, h) for p in outer]
            if len(pts_out) >= 3:
                draw.polygon(pts_out, fill=255)
            for hole in poly[1:]:
                pts_hole = [lonlat_to_xy(p[0], p[1], w, h) for p in hole]
                if len(pts_hole) >= 3:
                    draw.polygon(pts_hole, fill=0)
    return mask


def build_base_classification(land_mask: Image.Image, sea_anchors_ll, lonlat_to_xy, xy_to_lonlat, caspian_mask=False):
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
                if caspian_mask and 46.2 <= lon <= 55.2 and 36.2 <= lat <= 47.6:
                    cls[y][x] = 0
                else:
                    cls[y][x] = 2

    # Keep only ocean/seas reachable from declared sea anchors; tiny inland lakes -> 0.
    visited = bytearray(w * h)
    q = collections.deque()
    for alon, alat in sea_anchors_ll:
        ax, ay = lonlat_to_xy(alon, alat, w, h)
        ix, iy = max(0, min(w - 1, int(ax))), max(0, min(h - 1, int(ay)))
        if cls[iy][ix] == 2:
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

    # Clean tiny 1-2px land noise specks while keeping real islands like Malta/Singapore.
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
                if len(comp) < 3:
                    for cx, cy in comp:
                        cls[cy][cx] = 2
    return cls


def build_fbm_grid(cw: int, ch: int, seed: int):
    rng = random.Random(seed)
    octaves = [(32, 16, 0.45), (64, 32, 0.28), (128, 64, 0.17), (256, 128, 0.10)]
    acc = [[0.0] * cw for _ in range(ch)]
    for ow, oh, weight in octaves:
        img = Image.new("L", (ow, oh))
        img.putdata([rng.randint(0, 255) for _ in range(ow * oh)])
        up = img.resize((cw, ch), resample=Image.BICUBIC)
        px = up.load()
        inv = weight / 255.0
        for y in range(ch):
            row = acc[y]
            for x in range(cw):
                row[x] += px[x, y] * inv
    return acc


def build_distance_and_elevation(cls_c, cw: int, ch: int, relief_fbm, warp_fbm, mountain_ridges, xy_to_lonlat):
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
            wlon = lon + (wf - 0.5) * 2.8
            wlat = lat + (rf - 0.5) * 1.9
            e = min(0.24, dist_c[y][x] * 0.010)
            ridge_mod = 0.50 + 0.90 * rf
            for mlon, mlat, rx, ry, mh in mountain_ridges:
                dx = (wlon - mlon) / rx
                dy = (wlat - mlat) / ry
                d2 = dx * dx + dy * dy
                if d2 < 4.5:
                    e = max(e, mh * math.exp(-d2 * 0.90) * ridge_mod)
            e += (rf - 0.5) * 0.24
            elev_c[y][x] = max(0.0, min(1.35, e))
    return dist_c, elev_c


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


def partition_dijkstra(cls, w, h, seeds, target_val, start_id, warp_fbm, lonlat_to_xy, elev_c=None, seed_mults=None):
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


def build_relief_image(cls_c, cw: int, ch: int, dist_c, elev_c, relief_fbm) -> Image.Image:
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
                slope = -ex * 3.1 - ey * 3.1
                val = 0.62 + slope * 0.58 + (el - 0.25) * 0.18
                spx[x, y] = int(max(88, min(244, val * 255.0)))
    shade_smooth = shade_img.filter(ImageFilter.GaussianBlur(radius=0.7))
    return shade_smooth.resize((MAP_W, MAP_H), resample=Image.BILINEAR).convert("RGB")


def compute_interior_centroids(ids_c, cw: int, ch: int, total_ids: int):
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
            raise RuntimeError(f"ID {pid} has 0 coarse pixels!")
        pix_set = set(pixels)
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
        centroids[pid] = (best_p[0] * SCALE + SCALE * 0.5, best_p[1] * SCALE + SCALE * 0.5)
    return centroids


def hex_to_rgb(h: str):
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def build_scenario(gj, cfg):
    slug = cfg["slug"]
    print(f"\n=== Building real-world scenario: {cfg['title']} ({slug}) ===")
    assert len(cfg["land_seeds"]) == 100, f"{slug}: expected 100 land seeds, got {len(cfg['land_seeds'])}"
    assert len(cfg["sea_seeds"]) == 24, f"{slug}: expected 24 sea seeds, got {len(cfg['sea_seeds'])}"

    lonlat_to_xy, xy_to_lonlat = make_projector(cfg["bounds"])
    land_c = rasterize_land_mask(gj, cfg["bounds"], CW, CH, lonlat_to_xy)
    cls_c = build_base_classification(
        land_c,
        cfg["sea_anchors"],
        lonlat_to_xy,
        xy_to_lonlat,
        caspian_mask=cfg.get("caspian_mask", False),
    )

    relief_fbm = build_fbm_grid(CW, CH, seed=cfg["seed"])
    warp_fbm = build_fbm_grid(CW, CH, seed=cfg["seed"] + 1)
    dist_c, elev_c = build_distance_and_elevation(cls_c, CW, CH, relief_fbm, warp_fbm, cfg["mountain_ridges"], xy_to_lonlat)

    land_coords = [(s[2], s[3]) for s in cfg["land_seeds"]]
    land_mults = cfg.get("land_mults", [1.0] * 100)
    land_ids_c = partition_dijkstra(cls_c, CW, CH, land_coords, 1, 1, warp_fbm, lonlat_to_xy, elev_c=elev_c, seed_mults=land_mults)

    sea_coords = [(s[1], s[2]) for s in cfg["sea_seeds"]]
    sea_ids_c = partition_dijkstra(cls_c, CW, CH, sea_coords, 2, 101, warp_fbm, lonlat_to_xy)

    ids_c = [[0] * CW for _ in range(CH)]
    for y in range(CH):
        for x in range(CW):
            if land_ids_c[y][x] > 0:
                ids_c[y][x] = land_ids_c[y][x]
            elif sea_ids_c[y][x] > 0:
                ids_c[y][x] = sea_ids_c[y][x]

    present = set()
    for y in range(CH):
        present.update(ids_c[y])
    missing = [pid for pid in range(1, 125) if pid not in present]
    if missing:
        raise RuntimeError(f"{slug}: Missing IDs: {missing}")

    id_img_c = Image.new("RGBA", (CW, CH), (0, 0, 0, 255))
    cpx = id_img_c.load()
    for y in range(CH):
        for x in range(CW):
            pid = ids_c[y][x]
            cpx[x, y] = (pid & 255, (pid >> 8) & 255, 0, 255)
    id_img_full = id_img_c.resize((MAP_W, MAP_H), resample=Image.NEAREST)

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

    for a, b in cfg["extra_sea_links"]:
        adj[a].add(b)
        adj[b].add(a)

    name_to_id = {s[1]: i + 1 for i, s in enumerate(cfg["land_seeds"])}
    for na, nb in cfg["extra_land_straits"]:
        ia, ib = name_to_id[na], name_to_id[nb]
        adj[ia].add(ib)
        adj[ib].add(ia)

    s_vis = {101}
    sq = collections.deque([101])
    while sq:
        cur = sq.popleft()
        for nb in adj[cur]:
            if 101 <= nb <= 124 and nb not in s_vis:
                s_vis.add(nb)
                sq.append(nb)
    if len(s_vis) != 24:
        unreached = sorted(set(range(101, 125)) - s_vis)
        raise RuntimeError(f"{slug}: Sea graph disconnected ({len(s_vis)}/24), unreached: {unreached}")

    centroids = compute_interior_centroids(ids_c, CW, CH, 124)
    fpx = id_img_full.load()
    for pid in range(1, 125):
        cx, cy = centroids[pid]
        r, g, _, _ = fpx[int(cx), int(cy)]
        dec = r + (g << 8)
        if dec != pid:
            raise RuntimeError(f"{slug}: Centroid mismatch ID {pid} at ({cx},{cy}): got {dec}")

    relief_img = build_relief_image(cls_c, CW, CH, dist_c, elev_c, relief_fbm)

    provinces_out = []
    by_nation = collections.defaultdict(list)
    cap_by_nation = {}

    for i, (nat_id, pname, lon, lat, terrain, is_vp, tax, mp, is_cap) in enumerate(cfg["land_seeds"]):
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

    for j, (sname, lon, lat, sterrain) in enumerate(cfg["sea_seeds"]):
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

    for p in provinces_out:
        if not p["neighbors"]:
            raise RuntimeError(f"{slug}: Isolated province {p['id']} ({p['name']})")

    nations_out = []
    starting_armies = {}
    for nspec in cfg["nations"]:
        nid = nspec["id"]
        nations_out.append({
            "id": nid,
            "name": nspec["name"],
            "adjective": nspec["adjective"],
            "color_hex": nspec["color_hex"],
            "ideology": nspec["ideology"],
            "capital_id": cap_by_nation[nid],
            "treasury": nspec["treasury"],
            "manpower": nspec["manpower"],
            "starting_provinces": sorted(by_nation[nid]),
            "flag_pattern": nspec["flag_pattern"],
            "flag_colors": nspec["flag_colors"],
        })
        starting_armies[nid] = {
            "capital_regiments": nspec.get("cap_regs", 3),
            "border_regiments": nspec.get("border_regs", 2),
        }

    out_dir = REPO_ROOT / "scenarios" / slug
    data_dir = out_dir / "data"
    data_dir.mkdir(parents=True, exist_ok=True)

    id_img_full.save(out_dir / "provinces_id.png", format="PNG")
    relief_img.save(out_dir / "relief_map.png", format="PNG")
    (out_dir / "provinces.json").write_text(
        json.dumps({"schema_version": "1.0.0", "map_width": MAP_W, "map_height": MAP_H, "land_count": 100, "sea_count": 24, "provinces": provinces_out}, indent="\t", sort_keys=True) + "\n",
        encoding="utf-8",
    )
    (out_dir / "scenario.json").write_text(
        json.dumps({
            "schema_version": "1.0.0",
            "scenario_id": slug,
            "name": cfg["title"],
            "start_turn": 1,
            "start_year": cfg["start_year"],
            "start_month": cfg["start_month"],
            "player_nation_id": cfg["player_nation_id"],
            "nations": nations_out,
            "active_occupations": [],
            "starting_diplomacy": cfg["starting_diplomacy"],
            "starting_armies": starting_armies,
        }, indent="\t", sort_keys=True) + "\n",
        encoding="utf-8",
    )
    (out_dir / "mod_meta.json").write_text(
        json.dumps({
            "schema_version": "1.0.0",
            "slug": slug,
            "title": cfg["title"],
            "author": "Sovereign Front Historical Team",
            "description": cfg["description"],
        }, indent="\t", sort_keys=True) + "\n",
        encoding="utf-8",
    )
    (data_dir / "events.json").write_text(
        json.dumps({"schema_version": "1.0.0", "events": cfg["events"]}, indent="\t", sort_keys=True) + "\n",
        encoding="utf-8",
    )
    if "unit_overrides" in cfg:
        base_units = json.loads((REPO_ROOT / "data" / "units.json").read_text(encoding="utf-8"))
        for uid, ov in cfg["unit_overrides"].items():
            if uid in base_units["units"]:
                base_units["units"][uid]["display_name"] = ov["display_name"]
                base_units["units"][uid]["short_label"] = ov["short_label"]
        (data_dir / "units.json").write_text(
            json.dumps(base_units, indent="\t", sort_keys=True) + "\n", encoding="utf-8"
        )

    # Diagnostic full-theater composite PNG.
    nat_colors = {n["id"]: hex_to_rgb(n["color_hex"]) for n in cfg["nations"]}
    pid_to_nat = {i + 1: s[0] for i, s in enumerate(cfg["land_seeds"])}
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
                comp_px[x, y] = (int(min(255, 24 * bathy)), int(min(255, 50 * bathy)), int(min(255, 76 * bathy)))
            else:
                r0, g0, b0 = nat_colors[pid_to_nat[pid]]
                shade = 0.62 + 0.54 * sh
                is_border = False
                is_nat_border = False
                my_nat = pid_to_nat[pid]
                for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                    if 0 <= nx < CW and 0 <= ny < CH:
                        npid = ids_c[ny][nx]
                        if npid != pid:
                            is_border = True
                            if 1 <= npid <= 100 and pid_to_nat[npid] != my_nat:
                                is_nat_border = True
                if is_nat_border:
                    comp_px[x, y] = (20, 16, 14)
                elif is_border:
                    comp_px[x, y] = (int(r0 * shade * 0.58), int(g0 * shade * 0.58), int(b0 * shade * 0.58))
                else:
                    comp_px[x, y] = (int(min(255, r0 * shade)), int(min(255, g0 * shade)), int(min(255, b0 * shade)))
    extent_path = Path(f"/tmp/{slug}_extent.png")
    comp.resize((1280, 640), resample=Image.BILINEAR).save(extent_path, format="PNG")
    print(f"[OK] Wrote {out_dir} and {extent_path}")
    for nid in sorted(by_nation.keys()):
        print(f"  {nid:13s}: {len(by_nation[nid]):2d} provs | Cap: {cfg['land_seeds'][cap_by_nation[nid] - 1][1]} (#{cap_by_nation[nid]})")


# =====================================================================
# SCENARIO 1: STORM OVER EUROPE: 1936
# =====================================================================
EUROPE_1936 = {
    "slug": "europe_1936",
    "title": "Storm Over Europe: 1936",
    "description": "January 1936: Command Europe's great powers across real coastlines from the Atlantic and North Sea to Moscow, Rome, and Cairo.",
    "bounds": (-11.0, 49.0, 29.5, 61.0),
    "seed": 1936,
    "start_year": 1936,
    "start_month": 1,
    "player_nation_id": "britain",
    "caspian_mask": True,
    "sea_anchors": [(-5.0, 50.0), (3.0, 56.0), (19.0, 57.0), (18.0, 36.0), (33.0, 43.0)],
    "nations": [
        {"id": "britain", "name": "United Kingdom", "adjective": "British", "color_hex": "#C44545", "ideology": "republic", "flag_pattern": "canton", "flag_colors": ["#1E3F66", "#C44545", "#F2EAD3"], "treasury": 560, "manpower": 64000, "cap_regs": 3, "border_regs": 2},
        {"id": "france", "name": "French Republic", "adjective": "French", "color_hex": "#3569B0", "ideology": "republic", "flag_pattern": "tricolor_v", "flag_colors": ["#234A82", "#EDE6D6", "#B33636"], "treasury": 540, "manpower": 68000, "cap_regs": 3, "border_regs": 2},
        {"id": "germany", "name": "German Reich", "adjective": "German", "color_hex": "#4E5863", "ideology": "autocracy", "flag_pattern": "tricolor_h", "flag_colors": ["#1E2228", "#EDE6D6", "#A62E2E"], "treasury": 580, "manpower": 78000, "cap_regs": 3, "border_regs": 2},
        {"id": "italy", "name": "Kingdom of Italy", "adjective": "Italian", "color_hex": "#3F8C54", "ideology": "autocracy", "flag_pattern": "tricolor_v", "flag_colors": ["#2E7A45", "#EDE6D6", "#B33636"], "treasury": 470, "manpower": 58000, "cap_regs": 2, "border_regs": 2},
        {"id": "soviet", "name": "Soviet Union", "adjective": "Soviet", "color_hex": "#A32626", "ideology": "empire", "flag_pattern": "bicolor_star", "flag_colors": ["#A32626", "#7D1B1B", "#E8C547"], "treasury": 550, "manpower": 92000, "cap_regs": 3, "border_regs": 2},
        {"id": "poland", "name": "Polish Republic", "adjective": "Polish", "color_hex": "#D46A7E", "ideology": "republic", "flag_pattern": "tricolor_h", "flag_colors": ["#F2EDE4", "#C93B4B", "#F2EDE4"], "treasury": 420, "manpower": 54000, "cap_regs": 2, "border_regs": 2},
        {"id": "spain", "name": "Iberian Republic", "adjective": "Iberian", "color_hex": "#D9A436", "ideology": "republic", "flag_pattern": "tricolor_h", "flag_colors": ["#B83333", "#D9A436", "#5E3A73"], "treasury": 440, "manpower": 52000, "cap_regs": 2, "border_regs": 2},
        {"id": "turkey", "name": "Republic of Turkey", "adjective": "Turkish", "color_hex": "#C86438", "ideology": "republic", "flag_pattern": "bicolor_star", "flag_colors": ["#C86438", "#912922", "#F2EAD3"], "treasury": 430, "manpower": 56000, "cap_regs": 2, "border_regs": 2},
        {"id": "balkans", "name": "Danubian Entente", "adjective": "Danubian", "color_hex": "#6F5499", "ideology": "coalition", "flag_pattern": "tricolor_h", "flag_colors": ["#2D588A", "#EDE6D6", "#6F5499"], "treasury": 410, "manpower": 55000, "cap_regs": 2, "border_regs": 2},
        {"id": "nordics", "name": "Nordic Union", "adjective": "Nordic", "color_hex": "#2F7D9A", "ideology": "coalition", "flag_pattern": "nordic_cross", "flag_colors": ["#265F80", "#E8C547", "#EDE6D6"], "treasury": 460, "manpower": 48000, "cap_regs": 2, "border_regs": 2},
    ],
    "land_seeds": [
        # britain (9)
        ("britain", "London", -0.12, 51.51, "urban", True, 7, 6, True),
        ("britain", "Birmingham", -1.89, 52.49, "urban", False, 5, 4, False),
        ("britain", "Manchester", -2.24, 53.48, "plains", True, 5, 4, False),
        ("britain", "Edinburgh", -3.19, 55.95, "hills", False, 4, 3, False),
        ("britain", "Glasgow", -4.25, 55.86, "hills", False, 4, 3, False),
        ("britain", "Belfast", -5.93, 54.60, "plains", False, 3, 3, False),
        ("britain", "Dublin", -6.26, 53.35, "plains", False, 4, 3, False),
        ("britain", "Gibraltar", -5.35, 36.14, "hills", True, 3, 2, False),
        ("britain", "Malta", 14.51, 35.90, "plains", False, 2, 1, False),
        # france (12)
        ("france", "Paris", 2.35, 48.86, "urban", True, 7, 6, True),
        ("france", "Lyon", 4.83, 45.76, "hills", False, 4, 4, False),
        ("france", "Marseille", 5.37, 43.30, "plains", True, 5, 4, False),
        ("france", "Bordeaux", -0.58, 44.84, "plains", False, 4, 3, False),
        ("france", "Lille", 3.06, 50.63, "plains", True, 4, 4, False),
        ("france", "Strasbourg", 7.75, 48.57, "forest", False, 4, 4, False),
        ("france", "Brest", -4.49, 48.39, "hills", False, 3, 3, False),
        ("france", "Toulouse", 1.44, 43.60, "plains", False, 4, 3, False),
        ("france", "Brussels", 4.35, 50.85, "urban", False, 5, 4, False),
        ("france", "Amsterdam", 4.90, 52.37, "marsh", False, 5, 3, False),
        ("france", "Algiers", 3.06, 36.75, "desert", False, 3, 3, False),
        ("france", "Tunis", 10.18, 36.81, "desert", False, 3, 2, False),
        # germany (11)
        ("germany", "Berlin", 13.40, 52.52, "urban", True, 7, 6, True),
        ("germany", "Munich", 11.58, 48.14, "hills", True, 5, 4, False),
        ("germany", "Hamburg", 9.99, 53.55, "plains", True, 5, 4, False),
        ("germany", "Frankfurt", 8.68, 50.11, "plains", False, 5, 4, False),
        ("germany", "Cologne", 6.96, 50.94, "urban", False, 5, 4, False),
        ("germany", "Leipzig", 12.37, 51.34, "plains", False, 4, 4, False),
        ("germany", "Breslau", 17.04, 51.11, "plains", False, 4, 4, False),
        ("germany", "Konigsberg", 20.51, 54.71, "forest", False, 4, 3, False),
        ("germany", "Vienna", 16.37, 48.21, "urban", True, 5, 4, False),
        ("germany", "Prague", 14.43, 50.08, "hills", False, 5, 4, False),
        ("germany", "Zurich", 8.54, 47.37, "mountains", False, 4, 3, False),
        # italy (9)
        ("italy", "Rome", 12.50, 41.90, "urban", True, 6, 5, True),
        ("italy", "Milan", 9.19, 45.46, "urban", True, 5, 4, False),
        ("italy", "Venice", 12.32, 45.44, "marsh", False, 4, 3, False),
        ("italy", "Turin", 7.69, 45.07, "mountains", False, 4, 3, False),
        ("italy", "Florence", 11.25, 43.77, "hills", False, 4, 3, False),
        ("italy", "Naples", 14.27, 40.85, "hills", True, 4, 4, False),
        ("italy", "Sicily", 14.02, 37.60, "hills", False, 3, 3, False),
        ("italy", "Sardinia", 9.02, 40.12, "hills", False, 2, 2, False),
        ("italy", "Tripoli", 13.19, 32.89, "desert", False, 3, 2, False),
        # soviet (16)
        ("soviet", "Moscow", 37.62, 55.76, "urban", True, 7, 7, True),
        ("soviet", "Leningrad", 30.34, 59.93, "marsh", True, 6, 5, False),
        ("soviet", "Kiev", 30.52, 50.45, "plains", True, 5, 5, False),
        ("soviet", "Minsk", 27.56, 53.90, "forest", False, 4, 4, False),
        ("soviet", "Smolensk", 32.04, 54.78, "forest", False, 3, 4, False),
        ("soviet", "Kharkov", 36.23, 49.99, "plains", False, 4, 4, False),
        ("soviet", "Odessa", 30.72, 46.48, "plains", True, 4, 4, False),
        ("soviet", "Sevastopol", 33.52, 44.62, "hills", False, 4, 3, False),
        ("soviet", "Rostov", 39.72, 47.24, "plains", False, 4, 4, False),
        ("soviet", "Stalingrad", 44.51, 48.71, "plains", True, 5, 5, False),
        ("soviet", "Voronezh", 39.20, 51.67, "plains", False, 3, 4, False),
        ("soviet", "Kursk", 36.19, 51.74, "plains", False, 3, 4, False),
        ("soviet", "Gorky", 44.00, 56.33, "forest", False, 4, 4, False),
        ("soviet", "Riga", 24.11, 56.95, "forest", False, 3, 3, False),
        ("soviet", "Tallinn", 24.75, 59.44, "forest", False, 3, 2, False),
        ("soviet", "Tbilisi", 44.79, 41.72, "mountains", False, 3, 3, False),
        # poland (8)
        ("poland", "Warsaw", 21.01, 52.23, "urban", True, 5, 5, True),
        ("poland", "Krakow", 19.94, 50.06, "hills", False, 4, 4, False),
        ("poland", "Danzig", 18.65, 54.35, "plains", True, 4, 3, False),
        ("poland", "Poznan", 16.93, 52.41, "plains", False, 3, 3, False),
        ("poland", "Lodz", 19.46, 51.76, "plains", False, 3, 4, False),
        ("poland", "Lwow", 24.03, 49.84, "hills", False, 3, 3, False),
        ("poland", "Wilno", 25.28, 54.69, "forest", False, 3, 3, False),
        ("poland", "Kaunas", 23.90, 54.90, "forest", False, 2, 2, False),
        # spain (8)
        ("spain", "Madrid", -3.70, 40.42, "urban", True, 5, 5, True),
        ("spain", "Barcelona", 2.17, 41.39, "hills", True, 5, 4, False),
        ("spain", "Seville", -5.98, 37.39, "plains", False, 4, 3, False),
        ("spain", "Valencia", -0.38, 39.47, "plains", False, 4, 3, False),
        ("spain", "Bilbao", -2.93, 43.26, "mountains", False, 3, 3, False),
        ("spain", "Lisbon", -9.14, 38.72, "hills", True, 4, 3, False),
        ("spain", "Porto", -8.63, 41.16, "hills", False, 3, 3, False),
        ("spain", "Casablanca", -7.59, 33.57, "desert", False, 3, 2, False),
        # turkey (9)
        ("turkey", "Ankara", 32.86, 39.93, "hills", True, 5, 5, True),
        ("turkey", "Istanbul", 28.98, 41.01, "urban", True, 5, 4, False),
        ("turkey", "Izmir", 27.14, 38.42, "plains", False, 4, 3, False),
        ("turkey", "Adana", 35.33, 37.00, "plains", False, 3, 3, False),
        ("turkey", "Trabzon", 39.72, 41.00, "mountains", False, 2, 3, False),
        ("turkey", "Erzurum", 41.27, 39.90, "mountains", False, 2, 3, False),
        ("turkey", "Damascus", 36.29, 33.51, "desert", False, 3, 3, False),
        ("turkey", "Cairo", 31.24, 30.04, "urban", True, 5, 4, False),
        ("turkey", "Alexandria", 29.92, 31.20, "plains", False, 4, 3, False),
        # balkans (10)
        ("balkans", "Belgrade", 20.46, 44.81, "plains", True, 4, 4, True),
        ("balkans", "Bucharest", 26.10, 44.43, "plains", True, 4, 4, False),
        ("balkans", "Budapest", 19.04, 47.50, "plains", False, 4, 4, False),
        ("balkans", "Sofia", 23.32, 42.70, "mountains", False, 3, 3, False),
        ("balkans", "Athens", 23.73, 37.98, "hills", True, 4, 3, False),
        ("balkans", "Zagreb", 15.98, 45.81, "hills", False, 3, 3, False),
        ("balkans", "Sarajevo", 18.41, 43.86, "mountains", False, 2, 3, False),
        ("balkans", "Salonika", 22.94, 40.64, "plains", False, 3, 3, False),
        ("balkans", "Crete", 25.15, 35.34, "hills", False, 2, 2, False),
        ("balkans", "Cluj", 23.62, 46.77, "mountains", False, 3, 3, False),
        # nordics (8)
        ("nordics", "Stockholm", 18.07, 59.33, "forest", True, 5, 4, True),
        ("nordics", "Oslo", 10.75, 59.91, "mountains", True, 4, 3, False),
        ("nordics", "Copenhagen", 12.57, 55.68, "plains", True, 4, 3, False),
        ("nordics", "Helsinki", 24.94, 60.17, "forest", False, 4, 3, False),
        ("nordics", "Gothenburg", 11.97, 57.71, "forest", False, 3, 3, False),
        ("nordics", "Bergen", 5.32, 60.39, "mountains", False, 2, 2, False),
        ("nordics", "Malmo", 13.00, 55.61, "plains", False, 3, 3, False),
        ("nordics", "Turku", 22.27, 60.45, "forest", False, 2, 2, False),
    ],
    "sea_seeds": [
        ("North Atlantic", -9.0, 54.5, "sea"),
        ("Irish Sea", -5.2, 53.6, "sea"),
        ("Celtic Sea", -7.5, 49.5, "sea"),
        ("Bay of Biscay", -4.5, 45.8, "sea"),
        ("English Channel", -1.2, 50.2, "strait"),
        ("North Sea", 3.5, 55.5, "sea"),
        ("Norwegian Sea", 1.5, 59.6, "sea"),
        ("Skagerrak", 9.8, 57.8, "strait"),
        ("Western Baltic", 12.5, 54.8, "sea"),
        ("Eastern Baltic", 19.5, 56.5, "sea"),
        ("Gulf of Finland", 26.5, 59.9, "sea"),
        ("Strait of Gibraltar", -5.5, 36.0, "strait"),
        ("Alboran Sea", -2.5, 36.0, "sea"),
        ("Balearic Sea", 2.0, 39.5, "sea"),
        ("Gulf of Lion", 5.5, 41.8, "sea"),
        ("Tyrrhenian Sea", 12.2, 39.8, "sea"),
        ("Adriatic Sea", 15.8, 43.2, "sea"),
        ("Ionian Sea", 18.5, 37.2, "sea"),
        ("Aegean Sea", 25.0, 38.6, "sea"),
        ("Levantine Sea", 31.0, 33.8, "sea"),
        ("Libyan Sea", 17.5, 33.5, "sea"),
        ("Western Black Sea", 31.2, 43.2, "sea"),
        ("Eastern Black Sea", 37.8, 42.8, "sea"),
        ("Sea of Azov", 36.8, 46.2, "sea"),
    ],
    "extra_sea_links": [
        (101, 102), (101, 103), (101, 107), (102, 103), (103, 104), (103, 105),
        (104, 112), (105, 106), (106, 107), (106, 108), (108, 109), (109, 110),
        (110, 111), (112, 113), (113, 114), (114, 115), (115, 116), (116, 118),
        (117, 118), (118, 119), (118, 121), (119, 120), (119, 122), (120, 121),
        (122, 123), (123, 124),
    ],
    "extra_land_straits": [
        ("London", "Lille"),
        ("Belfast", "Glasgow"),
        ("Copenhagen", "Malmo"),
        ("Gibraltar", "Casablanca"),
        ("Naples", "Sicily"),
        ("Istanbul", "Izmir"),
        ("Athens", "Crete"),
    ],
    "mountain_ridges": [
        (10.0, 46.6, 5.2, 1.3, 0.95),   # Alps
        (0.5, 42.6, 3.0, 0.8, 0.78),    # Pyrenees
        (13.2, 42.5, 2.0, 3.2, 0.62),   # Apennines
        (23.2, 47.0, 4.0, 2.2, 0.72),   # Carpathians
        (18.5, 43.2, 3.5, 1.8, 0.65),   # Dinaric Alps
        (23.8, 42.1, 2.8, 1.3, 0.62),   # Balkans
        (12.5, 60.5, 3.8, 2.8, 0.78),   # Scandinavian
        (-4.5, 57.0, 1.8, 1.5, 0.56),   # Scottish Highlands
        (43.5, 42.5, 4.2, 1.3, 0.96),   # Caucasus
        (34.5, 40.9, 6.2, 1.1, 0.70),   # Pontic
        (33.5, 37.2, 5.5, 1.1, 0.72),   # Taurus
        (-3.5, 32.5, 5.5, 1.2, 0.68),   # Atlas
    ],
    "starting_diplomacy": [
        {"a": "italy", "b": "balkans", "status": "AT_WAR", "relations": -80},
        {"a": "germany", "b": "poland", "status": "TRUCE", "relations": -75, "truce_until_turn": 3},
        {"a": "britain", "b": "france", "status": "ALLIED", "relations": 75},
        {"a": "france", "b": "poland", "status": "ALLIED", "relations": 55},
        {"a": "germany", "b": "italy", "status": "ALLIED", "relations": 60},
        {"a": "germany", "b": "france", "status": "NEUTRAL", "relations": -70},
        {"a": "germany", "b": "soviet", "status": "NON_AGGRESSION", "relations": -25},
        {"a": "soviet", "b": "poland", "status": "NEUTRAL", "relations": -60},
    ],
    "events": [
        {"id": "rhineland_crisis", "title": "Rhineland Remilitarization", "description": "Columns march across the Rhine bridges while capitals across Europe debate whether to mobilize or hold the line diplomatically.", "triggers": {"min_turn": 2, "random_chance": 0.60, "once_per_campaign": True}, "choices": [{"label": "Mobilize Frontier Corps", "flavor": "Display resolve at the cost of strained nerves.", "effects": {"treasury": -70, "spawn_regiment": "infantry", "relations_delta": -10}}, {"label": "Issue Diplomatic Demarche", "flavor": "Steady European nerves and save reserves.", "effects": {"stability": 0.05, "relations_delta": 10}}]},
        {"id": "rearmament_bill", "title": "Emergency Rearmament Bill", "description": "Parliament debates expanding heavy steel foundries and armored tank factories to match continental rivals.", "triggers": {"min_turn": 2, "min_provinces": 5, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Commission Armored Division", "flavor": "Deploy fresh tanks near the capital.", "effects": {"treasury": -100, "spawn_regiment": "armor", "research_progress": 12}}, {"label": "Fund Industrial Research", "flavor": "Accelerate modernization programs.", "effects": {"treasury": -45, "research_progress": 26, "stability": 0.02}}]},
        {"id": "mediterranean_convoy", "title": "Mediterranean Convoy Strain", "description": "Rival submarines and cruisers shadow vital merchant convoys passing between Gibraltar, Malta, and Alexandria.", "triggers": {"min_turn": 3, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Escort Merchant Shipping", "flavor": "Protect supply lines and stabilize markets.", "effects": {"treasury": -65, "stability": 0.04, "relations_delta": 8}}, {"label": "Seize Contraband Cargoes", "flavor": "Boost treasury revenues despite foreign protests.", "effects": {"treasury": 120, "relations_delta": -12}}]},
        {"id": "alpine_defense_line", "title": "Alpine Fortification Vote", "description": "Engineers submit blueprints for reinforced concrete bunkers and railway gun sidings across high mountain passes.", "triggers": {"min_turn": 3, "at_war": True, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Deploy Heavy Artillery Battery", "flavor": "Anchor the line with siege guns.", "effects": {"treasury": -85, "spawn_regiment": "artillery", "war_exhaustion": -0.02}}, {"label": "Train Defensive Engineers", "flavor": "Convert plans into lasting doctrine.", "effects": {"treasury": -40, "research_progress": 20, "stability": 0.04}}]},
        {"id": "london_naval_conference", "title": "Continental Naval Talks", "description": "Admirals gather to debate tonnage limits, drydock budgets, and dreadnought refits.", "triggers": {"min_turn": 2, "at_war": False, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Sign Tonnage Treaty", "flavor": "Lower tension and free funds for research.", "effects": {"treasury": 65, "relations_delta": 14, "stability": 0.03}}, {"label": "Expand Dockyard Funding", "flavor": "Prepare for maritime supremacy.", "effects": {"treasury": -60, "research_progress": 24}}]},
        {"id": "ruhr_steel_surplus", "title": "Record Industrial Output", "description": "Blast furnaces operate at peak capacity across the northern industrial belt, yielding a notable fiscal surplus.", "triggers": {"min_turn": 4, "min_provinces": 6, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Collect Corporate Tax", "flavor": "Bolster the state treasury immediately.", "effects": {"treasury": 155, "stability": -0.02}}, {"label": "Invest in Public Welfare", "flavor": "Ease domestic unrest and raise morale.", "effects": {"treasury": 50, "stability": 0.07, "manpower": 2500}}]},
        {"id": "eastern_border_incident", "title": "Eastern Frontier Clash", "description": "Skirmishes between armored cars and border guards along a foggy river crossing threaten a broader crisis.", "triggers": {"min_turn": 3, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Reinforce the Sector", "flavor": "Show iron resolve along the frontier.", "effects": {"manpower": -1000, "stability": 0.04, "relations_delta": -14}}, {"label": "Open Border Arbitration", "flavor": "Cool tempers and preserve trade.", "effects": {"treasury": -35, "relations_delta": 12, "war_exhaustion": -0.02}}]},
        {"id": "continental_general_strike", "title": "Railway & Dockyard Strike", "description": "Workers across major rail junctions halt freight trains demanding higher wages and shorter shifts.", "triggers": {"min_turn": 5, "min_war_exhaustion": 0.05, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Negotiate Wage Accords", "flavor": "Restore rail flow and ease exhaustion.", "effects": {"treasury": -80, "war_exhaustion": -0.06, "stability": 0.06}}, {"label": "Enforce Emergency Decree", "flavor": "Restart trains swiftly at political cost.", "effects": {"treasury": 40, "stability": -0.06, "war_exhaustion": 0.03}}]},
        {"id": "radar_chain_breakthrough", "title": "Early-Warning Radio Trial", "description": "Signals officers report crisp detection of aircraft formations across open water using coastal radio masts.", "triggers": {"min_turn": 4, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Prioritize Coastal Network", "flavor": "Boost research output significantly.", "effects": {"treasury": -55, "research_progress": 28, "stability": 0.02}}, {"label": "Sell Commercial Patents", "flavor": "Monetize dual-use electronics.", "effects": {"treasury": 110, "research_progress": 10}}]},
        {"id": "european_peace_congress", "title": "Appeal for Continental Peace", "description": "Neutral states urge weary belligerents to convene an emergency congress to relieve mounting casualties.", "triggers": {"min_turn": 6, "at_war": True, "min_war_exhaustion": 0.08, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Endorse Red Cross Relief", "flavor": "Calm the home front and restore morale.", "effects": {"treasury": -65, "war_exhaustion": -0.07, "stability": 0.05}}, {"label": "Demand Total Victory", "flavor": "Rally recruits for a decisive push.", "effects": {"manpower": 3500, "war_exhaustion": 0.03, "stability": -0.03}}]},
    ],
}


# =====================================================================
# SCENARIO 2: DRAGON & CHRYSANTHEMUM: 1860
# =====================================================================
EAST_ASIA_1860 = {
    "slug": "east_asia_1860",
    "title": "Dragon & Chrysanthemum: 1860",
    "description": "April 1860: Navigate the Taiping Rebellion, Tokugawa twilight, British India, Siam, Dai Nam, and the spice seas across real East Asian coastlines.",
    "bounds": (72.0, 156.0, -9.0, 45.0),
    "seed": 1860,
    "start_year": 1860,
    "start_month": 4,
    "player_nation_id": "japan",
    "caspian_mask": False,
    "sea_anchors": [(148.0, 28.0), (115.0, 15.0), (134.0, 39.0), (88.0, 14.0), (120.0, -4.0), (146.0, 43.5)],
    "nations": [
        {"id": "japan", "name": "Tokugawa Shogunate", "adjective": "Japanese", "color_hex": "#C83E4D", "ideology": "autocracy", "flag_pattern": "bicolor_star", "flag_colors": ["#F2EDE4", "#C83E4D", "#C83E4D"], "treasury": 520, "manpower": 56000, "cap_regs": 3, "border_regs": 2},
        {"id": "qing", "name": "Qing Empire", "adjective": "Qing", "color_hex": "#D4A528", "ideology": "empire", "flag_pattern": "bicolor_star", "flag_colors": ["#D4A528", "#B38518", "#2B4A8A"], "treasury": 620, "manpower": 90000, "cap_regs": 3, "border_regs": 2},
        {"id": "taiping", "name": "Taiping Kingdom", "adjective": "Taiping", "color_hex": "#3B8C6E", "ideology": "coalition", "flag_pattern": "tricolor_h", "flag_colors": ["#D4A528", "#3B8C6E", "#A62E2E"], "treasury": 450, "manpower": 72000, "cap_regs": 3, "border_regs": 2},
        {"id": "joseon", "name": "Joseon Korea", "adjective": "Korean", "color_hex": "#3A66A8", "ideology": "autocracy", "flag_pattern": "canton", "flag_colors": ["#2B4F8A", "#F2EDE4", "#B83B32"], "treasury": 400, "manpower": 46000, "cap_regs": 2, "border_regs": 2},
        {"id": "russia_fe", "name": "Russian Far East", "adjective": "Russian", "color_hex": "#4B7A4B", "ideology": "empire", "flag_pattern": "tricolor_h", "flag_colors": ["#F2EDE4", "#2B4F8A", "#B83B32"], "treasury": 460, "manpower": 54000, "cap_regs": 2, "border_regs": 2},
        {"id": "raj", "name": "British East India", "adjective": "Raj", "color_hex": "#B84A39", "ideology": "empire", "flag_pattern": "canton", "flag_colors": ["#1E3F66", "#B84A39", "#F2EAD3"], "treasury": 580, "manpower": 74000, "cap_regs": 3, "border_regs": 2},
        {"id": "siam", "name": "Kingdom of Siam", "adjective": "Siamese", "color_hex": "#8E4E9C", "ideology": "autocracy", "flag_pattern": "tricolor_h", "flag_colors": ["#8E4E9C", "#F2EDE4", "#C8A44D"], "treasury": 410, "manpower": 48000, "cap_regs": 2, "border_regs": 2},
        {"id": "dainam", "name": "Dai Nam Empire", "adjective": "Vietnamese", "color_hex": "#C97832", "ideology": "empire", "flag_pattern": "tricolor_v", "flag_colors": ["#C97832", "#E8C547", "#A62E2E"], "treasury": 400, "manpower": 47000, "cap_regs": 2, "border_regs": 2},
        {"id": "philippines", "name": "Spanish Philippines", "adjective": "Philippine", "color_hex": "#C9A449", "ideology": "coalition", "flag_pattern": "saltire", "flag_colors": ["#F2EDE4", "#A62E2E", "#C9A449"], "treasury": 410, "manpower": 38000, "cap_regs": 2, "border_regs": 2},
        {"id": "indies", "name": "Maritime Sultanates", "adjective": "Archipelago", "color_hex": "#2D8A8A", "ideology": "republic", "flag_pattern": "nordic_cross", "flag_colors": ["#1F6363", "#E8C547", "#F2EDE4"], "treasury": 490, "manpower": 50000, "cap_regs": 2, "border_regs": 2},
    ],
    "unit_overrides": {
        "infantry": {"display_name": "Rifle Banners", "short_label": "RFL"},
        "armor": {"display_name": "Lancer Cavalry", "short_label": "LNC"},
        "artillery": {"display_name": "Field Cannon", "short_label": "CAN"},
        "fleet": {"display_name": "Steam Frigates", "short_label": "FRG"},
        "air_wing": {"display_name": "Recon Balloons", "short_label": "BAL"},
    },
    "land_seeds": [
        # japan (10)
        ("japan", "Edo", 139.69, 35.69, "urban", True, 7, 6, True),
        ("japan", "Kyoto", 135.77, 35.01, "urban", True, 5, 4, False),
        ("japan", "Osaka", 135.50, 34.69, "plains", False, 5, 4, False),
        ("japan", "Nagoya", 136.91, 35.18, "plains", False, 4, 4, False),
        ("japan", "Sendai", 140.87, 38.27, "hills", False, 3, 3, False),
        ("japan", "Hiroshima", 132.46, 34.39, "hills", False, 4, 3, False),
        ("japan", "Nagasaki", 129.88, 32.75, "hills", True, 4, 3, False),
        ("japan", "Kagoshima", 130.56, 31.60, "mountains", False, 3, 3, False),
        ("japan", "Kanazawa", 136.66, 36.56, "mountains", False, 3, 3, False),
        ("japan", "Sapporo", 141.35, 43.06, "forest", False, 3, 2, False),
        # qing (18)
        ("qing", "Peking", 116.41, 39.90, "urban", True, 7, 7, True),
        ("qing", "Tianjin", 117.20, 39.08, "plains", False, 5, 5, False),
        ("qing", "Mukden", 123.43, 41.80, "plains", True, 4, 5, False),
        ("qing", "Harbin", 126.64, 44.50, "forest", False, 4, 4, False),
        ("qing", "Jinan", 117.12, 36.65, "plains", False, 4, 5, False),
        ("qing", "Taiyuan", 112.55, 37.87, "mountains", False, 3, 4, False),
        ("qing", "Xian", 108.94, 34.34, "hills", False, 4, 4, False),
        ("qing", "Kaifeng", 114.31, 34.80, "plains", False, 4, 5, False),
        ("qing", "Lanzhou", 103.83, 36.06, "mountains", False, 3, 3, False),
        ("qing", "Chengdu", 104.07, 30.57, "plains", False, 5, 5, False),
        ("qing", "Chongqing", 106.55, 29.56, "mountains", False, 4, 4, False),
        ("qing", "Kunming", 102.83, 24.88, "mountains", False, 3, 4, False),
        ("qing", "Canton", 113.26, 23.13, "urban", True, 6, 5, False),
        ("qing", "Fuzhou", 119.30, 26.07, "hills", False, 4, 4, False),
        ("qing", "Taipei", 121.56, 25.03, "hills", True, 4, 3, False),
        ("qing", "Hami", 93.51, 42.82, "desert", False, 2, 2, False),
        ("qing", "Hohhot", 111.75, 40.84, "desert", False, 3, 3, False),
        ("qing", "Urga", 106.91, 44.60, "desert", False, 2, 2, False),
        # taiping (10)
        ("taiping", "Nanking", 118.80, 32.06, "urban", True, 6, 6, True),
        ("taiping", "Suzhou", 120.58, 31.30, "marsh", False, 5, 5, False),
        ("taiping", "Hangzhou", 120.15, 30.27, "plains", True, 5, 4, False),
        ("taiping", "Shanghai", 121.47, 31.23, "urban", True, 6, 5, False),
        ("taiping", "Ningbo", 121.55, 29.87, "hills", False, 4, 4, False),
        ("taiping", "Hefei", 117.23, 31.82, "plains", False, 4, 4, False),
        ("taiping", "Wuhan", 114.30, 30.59, "plains", True, 5, 5, False),
        ("taiping", "Nanchang", 115.86, 28.68, "hills", False, 4, 4, False),
        ("taiping", "Changsha", 112.94, 28.23, "hills", False, 4, 4, False),
        ("taiping", "Guilin", 110.29, 25.27, "mountains", False, 3, 3, False),
        # joseon (7)
        ("joseon", "Hanseong", 126.98, 37.57, "urban", True, 5, 5, True),
        ("joseon", "Pyongyang", 125.76, 39.04, "hills", False, 3, 4, False),
        ("joseon", "Busan", 129.08, 35.18, "hills", True, 4, 3, False),
        ("joseon", "Daegu", 128.60, 35.87, "hills", False, 3, 3, False),
        ("joseon", "Gwangju", 126.85, 35.16, "plains", False, 3, 3, False),
        ("joseon", "Hamhung", 127.54, 39.92, "mountains", False, 2, 3, False),
        ("joseon", "Kaesong", 126.56, 37.97, "hills", False, 3, 3, False),
        # russia_fe (8)
        ("russia_fe", "Vladivostok", 131.89, 43.12, "hills", True, 5, 4, True),
        ("russia_fe", "Khabarovsk", 135.07, 44.80, "forest", False, 3, 3, False),
        ("russia_fe", "Blagoveshchensk", 127.53, 44.80, "forest", False, 3, 3, False),
        ("russia_fe", "Chita", 113.50, 44.50, "mountains", False, 2, 3, False),
        ("russia_fe", "Irkutsk", 104.28, 44.50, "forest", False, 3, 3, False),
        ("russia_fe", "Sakhalin", 142.73, 44.80, "forest", False, 2, 2, False),
        ("russia_fe", "Nikolayevsk", 140.73, 44.80, "forest", False, 2, 2, False),
        ("russia_fe", "Ulan-Ude", 107.60, 44.50, "mountains", False, 2, 2, False),
        # raj (12)
        ("raj", "Calcutta", 88.36, 22.57, "urban", True, 7, 6, True),
        ("raj", "Delhi", 77.21, 28.61, "urban", True, 6, 6, False),
        ("raj", "Agra", 78.01, 27.18, "plains", False, 5, 5, False),
        ("raj", "Patna", 85.14, 25.59, "plains", False, 4, 5, False),
        ("raj", "Dhaka", 90.41, 23.81, "marsh", False, 5, 5, False),
        ("raj", "Guwahati", 91.74, 26.14, "forest", False, 3, 3, False),
        ("raj", "Chittagong", 91.78, 22.36, "forest", False, 3, 3, False),
        ("raj", "Rangoon", 96.17, 16.87, "marsh", True, 4, 4, False),
        ("raj", "Mandalay", 96.08, 21.96, "hills", False, 4, 4, False),
        ("raj", "Madras", 80.27, 13.08, "plains", True, 5, 4, False),
        ("raj", "Penang", 100.33, 5.41, "forest", False, 4, 2, False),
        ("raj", "Singapore", 103.82, 1.35, "urban", True, 6, 3, False),
        # siam (8)
        ("siam", "Bangkok", 100.50, 13.76, "urban", True, 5, 4, True),
        ("siam", "Chiang Mai", 98.98, 18.79, "mountains", False, 3, 3, False),
        ("siam", "Ayutthaya", 100.57, 14.35, "plains", False, 4, 3, False),
        ("siam", "Korat", 102.10, 14.97, "hills", False, 3, 3, False),
        ("siam", "Phuket", 98.39, 7.88, "forest", False, 3, 2, False),
        ("siam", "Vientiane", 102.63, 17.97, "forest", False, 3, 3, False),
        ("siam", "Luang Prabang", 102.14, 19.89, "mountains", False, 2, 2, False),
        ("siam", "Phnom Penh", 104.92, 11.56, "marsh", True, 4, 3, False),
        # dainam (7)
        ("dainam", "Hue", 107.59, 16.46, "urban", True, 5, 4, True),
        ("dainam", "Hanoi", 105.85, 21.03, "plains", True, 5, 4, False),
        ("dainam", "Haiphong", 106.68, 20.84, "marsh", False, 3, 3, False),
        ("dainam", "Saigon", 106.63, 10.82, "marsh", True, 5, 4, False),
        ("dainam", "Da Nang", 108.20, 16.05, "hills", False, 3, 3, False),
        ("dainam", "Vinh", 105.68, 18.67, "hills", False, 3, 3, False),
        ("dainam", "Can Tho", 105.78, 10.05, "marsh", False, 3, 3, False),
        # philippines (7)
        ("philippines", "Manila", 120.98, 14.60, "urban", True, 5, 4, True),
        ("philippines", "Vigan", 120.39, 17.57, "hills", False, 3, 3, False),
        ("philippines", "Legazpi", 123.74, 13.14, "hills", False, 3, 2, False),
        ("philippines", "Cebu", 123.89, 10.32, "hills", True, 3, 2, False),
        ("philippines", "Iloilo", 122.56, 10.72, "plains", False, 3, 2, False),
        ("philippines", "Davao", 125.61, 7.07, "forest", False, 3, 2, False),
        ("philippines", "Zamboanga", 122.07, 6.92, "forest", False, 2, 2, False),
        # indies (13)
        ("indies", "Batavia", 106.85, -6.21, "urban", True, 6, 4, True),
        ("indies", "Surabaya", 112.75, -7.25, "plains", True, 4, 4, False),
        ("indies", "Bandung", 107.62, -6.91, "mountains", False, 4, 3, False),
        ("indies", "Aceh", 95.32, 5.55, "forest", False, 3, 3, False),
        ("indies", "Medan", 98.67, 3.59, "forest", False, 4, 3, False),
        ("indies", "Padang", 100.35, -0.95, "mountains", False, 3, 3, False),
        ("indies", "Palembang", 104.75, -2.99, "marsh", False, 4, 3, False),
        ("indies", "Brunei", 114.94, 4.90, "forest", True, 3, 2, False),
        ("indies", "Kuching", 110.34, 1.55, "forest", False, 3, 2, False),
        ("indies", "Pontianak", 109.34, -0.02, "marsh", False, 3, 2, False),
        ("indies", "Banjarmasin", 114.59, -3.32, "marsh", False, 3, 2, False),
        ("indies", "Makassar", 119.43, -5.14, "hills", True, 4, 3, False),
        ("indies", "Manado", 124.84, 1.47, "mountains", False, 3, 2, False),
    ],
    "sea_seeds": [
        ("Sea of Okhotsk", 147.0, 44.0, "sea"),
        ("Northern Sea of Japan", 137.0, 41.0, "sea"),
        ("Southern Sea of Japan", 132.5, 36.5, "sea"),
        ("Korea Strait", 129.0, 34.0, "strait"),
        ("Bohai Sea", 119.8, 38.6, "sea"),
        ("Yellow Sea", 123.0, 35.2, "sea"),
        ("East China Sea", 126.0, 29.0, "sea"),
        ("Taiwan Strait", 119.5, 24.4, "strait"),
        ("Philippine Sea", 132.0, 19.0, "sea"),
        ("Western Pacific", 148.0, 24.0, "sea"),
        ("South China Sea North", 115.0, 18.0, "sea"),
        ("South China Sea South", 111.5, 8.5, "sea"),
        ("Gulf of Tonkin", 108.0, 19.5, "sea"),
        ("Gulf of Thailand", 102.0, 9.5, "sea"),
        ("Sulu Sea", 120.0, 8.5, "sea"),
        ("Celebes Sea", 122.0, 3.0, "sea"),
        ("Banda Sea", 128.0, -5.0, "sea"),
        ("Java Sea", 112.0, -4.5, "sea"),
        ("Strait of Malacca", 100.8, 2.8, "strait"),
        ("Andaman Sea", 95.0, 12.0, "sea"),
        ("Bay of Bengal East", 90.0, 15.0, "sea"),
        ("Bay of Bengal West", 83.5, 13.5, "sea"),
        ("Eastern Indian Ocean", 92.0, -3.5, "sea"),
        ("Timor Sea", 122.0, -8.5, "sea"),
    ],
    "extra_sea_links": [
        (101, 102), (102, 103), (102, 110), (103, 104), (104, 106), (105, 106),
        (106, 107), (107, 108), (107, 109), (108, 111), (109, 110), (109, 111),
        (111, 112), (111, 113), (112, 114), (112, 115), (112, 118), (112, 119),
        (115, 116), (116, 117), (117, 118), (117, 124), (118, 123), (118, 124),
        (119, 120), (120, 121), (120, 123), (121, 122), (122, 123),
    ],
    "extra_land_straits": [
        ("Busan", "Nagasaki"),
        ("Sendai", "Sapporo"),
        ("Fuzhou", "Taipei"),
        ("Singapore", "Palembang"),
        ("Palembang", "Batavia"),
        ("Manila", "Cebu"),
        ("Cebu", "Davao"),
        ("Sakhalin", "Nikolayevsk"),
    ],
    "mountain_ridges": [
        (86.0, 28.5, 9.0, 2.0, 1.00),   # Himalayas
        (89.0, 34.0, 10.0, 4.0, 0.96),  # Tibetan Plateau
        (88.0, 38.0, 9.0, 1.8, 0.88),   # Kunlun
        (84.0, 42.5, 8.0, 1.5, 0.86),   # Tian Shan
        (92.0, 45.0, 7.0, 1.6, 0.80),   # Altai
        (107.0, 33.8, 4.8, 1.3, 0.72),  # Qinling
        (106.5, 17.5, 1.8, 5.0, 0.65),  # Annamite Range
        (137.8, 36.2, 1.8, 3.0, 0.78),  # Japanese Alps
        (100.5, -0.5, 2.0, 5.2, 0.68),  # Barisan (Sumatra)
        (115.5, 2.2, 2.8, 2.5, 0.62),   # Borneo Highlands
    ],
    "starting_diplomacy": [
        {"a": "qing", "b": "taiping", "status": "AT_WAR", "relations": -95},
        {"a": "raj", "b": "qing", "status": "AT_WAR", "relations": -75},
        {"a": "qing", "b": "joseon", "status": "ALLIED", "relations": 65},
        {"a": "japan", "b": "joseon", "status": "TRUCE", "relations": -45, "truce_until_turn": 5},
        {"a": "raj", "b": "indies", "status": "NON_AGGRESSION", "relations": 45},
        {"a": "dainam", "b": "siam", "status": "NEUTRAL", "relations": -60},
        {"a": "russia_fe", "b": "qing", "status": "NEUTRAL", "relations": -55},
    ],
    "events": [
        {"id": "bakumatsu_reform", "title": "Bakumatsu Modernization Debate", "description": "Court scholars urge adopting Western rifles, steam engines, and coastal forts while traditionalists defend the old order.", "triggers": {"min_turn": 2, "random_chance": 0.60, "once_per_campaign": True}, "choices": [{"label": "Import Modern Rifles & Tactics", "flavor": "Accelerate military modernization.", "effects": {"treasury": -75, "research_progress": 26, "stability": -0.02}}, {"label": "Strengthen Clan Discipline", "flavor": "Preserve stability and steady manpower.", "effects": {"stability": 0.06, "manpower": 2500}}]},
        {"id": "yangtze_armada", "title": "Steamers on the Yangtze", "description": "River gunboats carrying heavy field cannon offer decisive leverage along flooded Delta canals.", "triggers": {"min_turn": 2, "at_war": True, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Deploy Field Cannon Battery", "flavor": "Add artillery support at the capital.", "effects": {"treasury": -85, "spawn_regiment": "artillery", "war_exhaustion": -0.01}}, {"label": "Study Naval Engineering", "flavor": "Advance steam technology across ports.", "effects": {"treasury": -40, "research_progress": 22}}]},
        {"id": "treaty_port_tariff", "title": "Treaty Port Customs Surge", "description": "Tea, silk, and porcelain shipments pack harbor warehouses awaiting export across the monsoon routes.", "triggers": {"min_turn": 2, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Collect Maritime Tariffs", "flavor": "Direct windfall silver into the treasury.", "effects": {"treasury": 160, "relations_delta": -8}}, {"label": "Open Merchant Charters", "flavor": "Boost goodwill and scholarly exchanges.", "effects": {"treasury": 65, "relations_delta": 12, "research_progress": 12}}]},
        {"id": "ever_victorious_volunteers", "title": "Ever-Victorious Volunteers", "description": "Drilled rifle battalions trained by foreign officers offer to join our campaign along the front.", "triggers": {"min_turn": 3, "at_war": True, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Enlist the Rifle Banners", "flavor": "Reinforce the capital immediately.", "effects": {"treasury": -90, "spawn_regiment": "infantry", "stability": -0.02}}, {"label": "Adopt Their Drill Manuals", "flavor": "Improve long-term combat doctrine.", "effects": {"treasury": -45, "research_progress": 20, "stability": 0.03}}]},
        {"id": "spice_route_typhoon", "title": "South China Sea Typhoon", "description": "A violent late-summer typhoon scatters grain junks and damages timber quays along the southern coast.", "triggers": {"min_turn": 3, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Rebuild Granaries & Quays", "flavor": "Calm merchants and preserve morale.", "effects": {"treasury": -70, "stability": 0.05}}, {"label": "Divert Emergency Rice Tax", "flavor": "Offset costs at mild popular unrest.", "effects": {"treasury": 80, "stability": -0.04, "manpower": -800}}]},
        {"id": "steppe_cavalry_envoy", "title": "Northern Lancer Retainers", "description": "Frontier horsemen ride south through mountain passes offering elite cavalry service for silver stipends.", "triggers": {"min_turn": 3, "at_war": True, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Hire Lancer Cavalry", "flavor": "Deploy swift flankers at the capital.", "effects": {"treasury": -95, "spawn_regiment": "armor"}}, {"label": "Negotiate Safe Borders", "flavor": "Steady foreign relations cheaply.", "effects": {"relations_delta": 10, "stability": 0.03}}]},
        {"id": "silk_looms_boom", "title": "Regional Silk & Tea Boom", "description": "Favorable rains yield a bumper harvest across hillside estates, swelling domestic revenues.", "triggers": {"min_turn": 2, "at_war": False, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Tax the Export Guilds", "flavor": "Fill state coffers immediately.", "effects": {"treasury": 145, "stability": 0.02}}, {"label": "Endow Imperial Academies", "flavor": "Accelerate technical self-reliance.", "effects": {"treasury": 45, "research_progress": 25, "stability": 0.04}}]},
        {"id": "kurofune_warning", "title": "Black Ships on the Horizon", "description": "Steam-powered foreign squadrons anchor off our outer bay demanding coaling stations and diplomatic access.", "triggers": {"min_turn": 4, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Sign Pragmatic Trade Accord", "flavor": "Buy time for rapid modernization.", "effects": {"treasury": 60, "research_progress": 18, "relations_delta": 10}}, {"label": "Close the Harbor", "flavor": "Rally domestic loyalty at diplomatic cost.", "effects": {"stability": 0.06, "relations_delta": -14}}]},
        {"id": "monsoon_supply_strain", "title": "Monsoon Floods on Supply Roads", "description": "Swollen rivers wash out bridge approaches, stranding ammunition carts and exhausting garrison troops.", "triggers": {"min_turn": 5, "min_war_exhaustion": 0.06, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Release Relief Grain", "flavor": "Ease war exhaustion and protect stability.", "effects": {"treasury": -75, "war_exhaustion": -0.07, "stability": 0.05}}, {"label": "Levy Forced Labor", "flavor": "Keep the offensive moving at heavy strain.", "effects": {"treasury": 75, "manpower": -1200, "war_exhaustion": 0.03}}]},
        {"id": "imperial_foundry_opening", "title": "Coastal Arsenal Commissioned", "description": "New brick foundries begin casting bronze and iron cannon barrels without relying on distant imports.", "triggers": {"min_turn": 4, "min_provinces": 6, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Cast Reserve Field Guns", "flavor": "Equip a battery at the capital.", "effects": {"treasury": -80, "spawn_regiment": "artillery", "research_progress": 10}}, {"label": "Expand Metallurgy Schools", "flavor": "Push research progress ahead.", "effects": {"treasury": -40, "research_progress": 26, "stability": 0.03}}]},
    ],
}


def main():
    ensure_ne_geojson()
    gj = json.loads(NE_CACHE.read_text(encoding="utf-8"))
    build_scenario(gj, EUROPE_1936)
    build_scenario(gj, EAST_ASIA_1860)
    print("\nALL_NEW_REAL_MAPS_OK")


if __name__ == "__main__":
    main()
