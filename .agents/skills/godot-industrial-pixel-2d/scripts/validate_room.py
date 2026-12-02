#!/usr/bin/env python3
"""validate_room.py — Статический валидатор комнат, опор (без «парящих» объектов),
досягаемости маршрутов, логических каналов, флагов и графа мира (side-view И top-down!).

Использование:
  python3 scripts/validate_room.py rooms/                  # проверить все комнаты в папке
  python3 scripts/validate_room.py rooms/c1_bridge.json    # проверить одну комнату
  python3 scripts/validate_room.py rooms/ --strict         # падать даже на предупреждениях
  python3 scripts/validate_room.py rooms/ --graph /tmp/world_graph.json
"""
from __future__ import annotations

import argparse
from collections import deque
import json
from pathlib import Path
import sys

# Поддержка по умолчанию для типовых сущностей (можно переопределять полем props.support в JSON!)
# Значения: "floor", "ceiling", "air", "surface", "any"
DEFAULT_SUPPORT = {
    "spawn": "floor",
    "npc": "floor",
    "bronze_plate": "floor",
    "resonant_switch": "floor",
    "gate": "floor",
    "breakable": "floor",
    "paper_pile": "floor",
    "note": "floor",
    "stone_lantern": "floor",
    "bamboo": "floor",
    "torii_gate": "floor",
    "shrine_bell": "floor",
    "wood_sign": "floor",
    "enemy_drowned": "floor",
    "enemy_watchman": "floor",
    "enemy_lantern": "floor",
    "enemy_singer": "floor",
    "hanging_lamp": "ceiling",
    "grapple_anchor": "ceiling",
    "press": "floor",
    "bronze_platform": "air",
    "spirit_bridge": "air",
    "spirit_wisp": "air",
    "memory_shard": "air",
    "talisman": "air",
    "light": "any",
    "decor": "any",
    "hint": "any",
    "exit": "any",
    "dialogue_trigger": "any",
    "story_trigger": "any",
    "chapter_card": "any",
}

SIDE_CHARS = set(".#%=~^")
TOPDOWN_CHARS = set(".#%=~^,:-+T")  # . пол, # стена, % обрыв/высокий блок, = мост, ~ вода, ^ шипы, , трава, : дорога, + дверь, T дерево
TOPDOWN_BLOCK = set("#%T")


def load_rooms(paths: list[Path]) -> dict[str, tuple[Path, dict]]:
    rooms = {}
    files = []
    for p in paths:
        if p.is_dir():
            files.extend(sorted(p.glob("*.json")))
        elif p.is_file():
            files.append(p)
    for f in files:
        if f.parent.name == "meta" or f.name.startswith("."):
            continue
        data = json.loads(f.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or "map" not in data:
            continue
        rid = str(data.get("id") or f.stem)
        rooms[rid] = (f, data)
    return rooms


def ch_at(m: list[str], w: int, h: int, x: int, y: int) -> str:
    if 0 <= y < h and 0 <= x < w:
        return m[y][x]
    return "#"


def is_solid_side(c: str) -> bool:
    return c in ("#", "%")


def is_standable_side(c: str) -> bool:
    return c in ("#", "%", "=")


def check_topdown_reachability(m: list[str], w: int, h: int, spawns: list[tuple[int, int]], targets: list[tuple[str, int, int]]):
    """BFS-связность по полу для top-down карт: все выходы и интерактивы должны быть достижимы со спавна."""
    warnings = []
    if not spawns:
        return ["topdown: no spawn points found"]
    visited = set()
    q = deque()
    for sx, sy in spawns:
        if 0 <= sx < w and 0 <= sy < h and ch_at(m, w, h, sx, sy) not in TOPDOWN_BLOCK:
            visited.add((sx, sy))
            q.append((sx, sy))
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in visited:
                c = ch_at(m, w, h, nx, ny)
                if c not in TOPDOWN_BLOCK and c != "~":
                    visited.add((nx, ny))
                    q.append((nx, ny))
    for label, tx, ty in targets:
        # Target itself or any 4-neighbor (e.g. door embedded in wall)
        ok = (tx, ty) in visited or any((tx + dx, ty + dy) in visited for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        if not ok:
            warnings.append(f"topdown unreachable: {label} at ({tx},{ty}) is cut off from spawns")
    return warnings


def check_side_ledges(m: list[str], w: int, h: int, max_jump_tiles: int = 3):
    """Проверяет, нет ли уступов, до которых невозможно допрыгнуть (превышают max_jump_tiles без промежуточных платформ)."""
    warnings = []
    # Собираем все "поверхности" (клетки, на которых можно стоять)
    surfaces = []
    for y in range(1, h):
        x = 0
        while x < w:
            if is_standable_side(ch_at(m, w, h, x, y)) and not is_solid_side(ch_at(m, w, h, x, y - 1)):
                x2 = x
                while x2 + 1 < w and is_standable_side(ch_at(m, w, h, x2 + 1, y)) and not is_solid_side(ch_at(m, w, h, x2 + 1, y - 1)):
                    x2 += 1
                surfaces.append((x, x2, y))
                x = x2 + 1
            else:
                x += 1
    # Для каждого высокого островка проверяем, есть ли в пределах +/-7 клеток по X другая поверхность ниже не более чем на max_jump_tiles+1
    for x0, x1, y in surfaces:
        if y >= h - 3:
            continue
        reachable = False
        for ox0, ox1, oy in surfaces:
            if (ox0, ox1, oy) == (x0, x1, y):
                continue
            dx = 0 if (ox1 >= x0 and ox0 <= x1) else min(abs(ox0 - x1), abs(x0 - ox1))
            dy = oy - y  # >0 значит ox ниже (оттуда прыгаем вверх на y)
            if dx <= 7 and -2 <= dy <= max_jump_tiles + 1:
                reachable = True
                break
        if not reachable:
            warnings.append(f"ledge ({x0}..{x1}, y={y}) may exceed jump reach ({max_jump_tiles} tiles) without lift/grapple")
    return warnings


def validate_room(rid: str, data: dict, max_jump_tiles: int = 3):
    errors = []
    warnings = []
    perspective = str(data.get("perspective", "side")).lower()
    sz = data.get("size")
    m = data.get("map", [])
    if not isinstance(sz, list) or len(sz) != 2:
        return [f"{rid}: missing/invalid size"], [], {}
    w, h = int(sz[0]), int(sz[1])
    if len(m) != h:
        errors.append(f"map rows {len(m)} != {h}")
    allowed = TOPDOWN_CHARS if perspective == "topdown" else SIDE_CHARS
    for i, row in enumerate(m):
        if len(row) != w:
            errors.append(f"row {i}: length {len(row)} != {w}")
        bad = set(row) - allowed
        if bad:
            errors.append(f"row {i}: unknown map chars {sorted(bad)}")

    spawns = {}
    spawn_cells = []
    td_targets = []
    exits = []
    chan_drivers = set()
    chan_consumers = set()
    flag_writers = set()
    flag_readers = set()

    for idx, e in enumerate(data.get("entities", [])):
        if not isinstance(e, dict):
            continue
        etype = str(e.get("type", ""))
        eid = str(e.get("id", f"{etype}#{idx}"))
        props = e.get("props", {}) if isinstance(e.get("props"), dict) else {}
        support = str(props.get("support", DEFAULT_SUPPORT.get(etype, "any")))

        # Каналы и флаги
        if "channel" in props and props["channel"]:
            ch = str(props["channel"])
            if etype in ("bronze_plate", "resonant_switch", "stone_lantern", "lever", "button"):
                chan_drivers.add(ch)
            else:
                chan_consumers.add(ch)
        for req in props.get("requires", []) if isinstance(props.get("requires"), list) else []:
            chan_consumers.add(str(req))
        if "hold_channel" in props and props["hold_channel"]:
            chan_consumers.add(str(props["hold_channel"]))
        for fk in ("open_flag", "set_flag", "flag"):
            if props.get(fk):
                flag_writers.add(str(props[fk]))
        for fk in ("if", "off_flag", "alt_flag"):
            if props.get(fk):
                flag_readers.add(str(props[fk]).lstrip("!"))

        if etype == "spawn":
            sid = str(e.get("id", props.get("id", f"spawn{idx}")))
            spawns[sid] = e.get("cell", [0, 0])
            if "cell" in e:
                spawn_cells.append((int(e["cell"][0]), int(e["cell"][1])))

        if etype == "exit":
            exits.append({
                "to": str(props.get("to", "")),
                "spawn": str(props.get("spawn", "")),
                "rect": e.get("rect"),
                "cell": e.get("cell"),
            })

        # Геометрия и проверка опор (ГЛАВНАЯ ЗАЩИТА ОТ ПАРЯЩИХ ОБЪЕКТОВ!)
        if "cell" in e and isinstance(e["cell"], list) and len(e["cell"]) >= 2:
            cx, cy = int(e["cell"][0]), int(e["cell"][1])
            if not (0 <= cx < w and 0 <= cy < h):
                errors.append(f"{eid}: cell ({cx},{cy}) outside {w}x{h}")
                continue
            cur = ch_at(m, w, h, cx, cy)
            if perspective == "side":
                if is_solid_side(cur) and etype not in ("decor", "light", "chapter_card"):
                    errors.append(f"{eid} ({etype}): placed inside solid cell ({cx},{cy})")
                # Проверка парения для наземных сущностей!
                if support == "floor":
                    below = ch_at(m, w, h, cx, cy + 1)
                    if not is_standable_side(below):
                        # Ищем расстояние до ближайшего пола вниз
                        gap = 0
                        while cy + 1 + gap < h and not is_standable_side(ch_at(m, w, h, cx, cy + 1 + gap)):
                            gap += 1
                        # Учитываем декор-поверхности вроде столов? Для логических объектов это точно ошибка/варн!
                        msg = f"FLOATING: {eid} ({etype}) at ({cx},{cy}) has empty space below (gap={gap} cells = {gap*16} px)"
                        if etype in ("decor", "note"):
                            warnings.append(msg)
                        else:
                            errors.append(msg)
                elif support == "ceiling":
                    # Должен крепиться к потолку или иметь указанную длину подвеса (rope/chain/stem)
                    has_mount = bool(props.get("mount") or props.get("chain") or props.get("rope_to_top"))
                    above_solid = any(is_solid_side(ch_at(m, w, h, cx, yy)) for yy in range(0, cy))
                    if not above_solid and not has_mount:
                        warnings.append(f"UNANCHORED CEILING: {eid} ({etype}) at ({cx},{cy}) has no solid ceiling above and no mount prop")
            else:
                # Top-down проверки
                if cur in TOPDOWN_BLOCK and etype not in ("decor", "light", "exit"):
                    errors.append(f"{eid} ({etype}): placed inside blocking topdown cell ({cx},{cy})")
                if etype in ("exit", "npc", "stone_lantern", "resonant_switch", "note", "shrine_bell"):
                    td_targets.append((eid, cx, cy))

        if "rect" in e and isinstance(e["rect"], list) and len(e["rect"]) >= 4:
            rx, ry, rw, rh = [int(v) for v in e["rect"][:4]]
            if rx < 0 or ry < 0 or rx + rw > w or ry + rh > h:
                errors.append(f"{eid}: rect {e['rect']} outside {w}x{h}")
            if perspective == "topdown" and etype == "exit":
                td_targets.append((f"exit->{props.get('to')}", rx + rw // 2, ry + rh // 2))

    # Проверка незамкнутых каналов (внутри комнаты)
    for c in sorted(chan_consumers - chan_drivers):
        warnings.append(f"channel '{c}' consumed but has no driver in room {rid}")
    for c in sorted(chan_drivers - chan_consumers):
        warnings.append(f"channel '{c}' driven but unused in room {rid}")

    # Проверка проходимости
    if perspective == "topdown":
        warnings.extend(check_topdown_reachability(m, w, h, spawn_cells, td_targets))
    else:
        # Игнорируем проверку высоты, если в комнате есть лифт/крюк/платформа
        has_vertical_aid = any(
            e.get("type") in ("bronze_platform", "grapple_anchor", "lift")
            for e in data.get("entities", [])
            if isinstance(e, dict)
        )
        if not has_vertical_aid:
            warnings.extend(check_side_ledges(m, w, h, max_jump_tiles))

    meta = {
        "id": rid,
        "title": data.get("title", rid),
        "chapter": data.get("chapter", 1),
        "perspective": perspective,
        "size": [w, h],
        "spawns": spawns,
        "exits": exits,
        "channels_in": sorted(chan_consumers),
        "channels_out": sorted(chan_drivers),
        "flags_written": sorted(flag_writers),
        "flags_read": sorted(flag_readers),
        "errors": errors,
        "warnings": warnings,
    }
    return errors, warnings, meta


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", type=Path, nargs="+", help="Room JSON file(s) or directory")
    parser.add_argument("--max-jump", type=int, default=3, help="Max jumpable height in tiles (default 3 = 48px)")
    parser.add_argument("--strict", action="store_true", help="Treat warnings as failures")
    parser.add_argument("--graph", type=Path, help="Export world graph summary JSON")
    args = parser.parse_args()

    rooms = load_rooms(args.paths)
    if not rooms:
        print("No room JSON files found.", file=sys.stderr)
        return 1

    total_err = 0
    total_warn = 0
    graph = {}
    for rid, (_path, data) in rooms.items():
        errs, warns, meta = validate_room(rid, data, args.max_jump)
        graph[rid] = meta
        total_err += len(errs)
        total_warn += len(warns)
        if errs or warns:
            print(f"[{rid}] ({meta['perspective']}, {meta['size'][0]}x{meta['size'][1]}):")
            for e in errs:
                print(f"  ERROR: {e}")
            for w in warns:
                print(f"  WARN:  {w}")

    # Кросс-комнатная проверка переходов (exit -> target room + spawn)
    if len(rooms) > 1:
        cross_err = []
        incoming = {rid: 0 for rid in rooms}
        for rid, meta in graph.items():
            for ex in meta["exits"]:
                to = ex["to"]
                sp = ex["spawn"]
                if not to:
                    continue
                if to not in graph:
                    cross_err.append(f"{rid}: exit targets unknown room '{to}'")
                else:
                    incoming[to] += 1
                    if sp and sp not in graph[to]["spawns"]:
                        cross_err.append(f"{rid}: exit targets missing spawn '{sp}' in '{to}'")
        for ce in cross_err:
            total_err += 1
            print(f"[WORLD] ERROR: {ce}")

    if args.graph:
        args.graph.write_text(json.dumps(graph, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"Exported world graph -> {args.graph}")

    status = "FAIL" if (total_err > 0 or (args.strict and total_warn > 0)) else "OK"
    print(f"{status}: {len(rooms)} rooms, {total_err} errors, {total_warn} warnings")
    return 1 if status == "FAIL" else 0


if __name__ == "__main__":
    sys.exit(main())
