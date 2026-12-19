"""Flatten a Bambu Studio system profile into a standalone CLI profile."""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--profiles-root", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--name", required=True)
    return parser.parse_args()


def load_json(path: Path) -> dict[str, object]:
    return json.loads(path.read_text(encoding="utf-8"))


def build_name_index(root: Path) -> dict[str, list[Path]]:
    index: dict[str, list[Path]] = {}
    for path in root.rglob("*.json"):
        try:
            name = load_json(path).get("name")
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            continue
        if isinstance(name, str) and name:
            index.setdefault(name, []).append(path)
    return index


def select_parent(name: str, child_path: Path, index: dict[str, list[Path]]) -> Path:
    candidates = index.get(name, [])
    if not candidates:
        raise FileNotFoundError(f"Unable to resolve inherited profile {name!r} for {child_path}")
    same_directory = [path for path in candidates if path.parent == child_path.parent]
    if len(same_directory) == 1:
        return same_directory[0]
    same_vendor = [path for path in candidates if child_path.parents[1] in path.parents]
    if len(same_vendor) == 1:
        return same_vendor[0]
    if len(candidates) == 1:
        return candidates[0]
    raise RuntimeError(f"Ambiguous inherited profile {name!r}: {candidates}")


def flatten(path: Path, index: dict[str, list[Path]], stack: tuple[str, ...] = ()) -> dict[str, object]:
    current = load_json(path)
    current_name = str(current.get("name", path.stem))
    if current_name in stack:
        raise RuntimeError(f"Inheritance cycle: {' -> '.join((*stack, current_name))}")
    parent_name = current.get("inherits")
    if not isinstance(parent_name, str) or not parent_name:
        return current
    parent_path = select_parent(parent_name, path, index)
    merged = flatten(parent_path, index, (*stack, current_name))
    merged.update(current)
    return merged


def main() -> None:
    args = parse_args()
    source = args.input.resolve()
    profiles_root = args.profiles_root.resolve()
    output = args.output.resolve()
    flattened = flatten(source, build_name_index(profiles_root))
    source_name = str(load_json(source)["name"])
    flattened["name"] = args.name
    flattened["inherits"] = source_name
    flattened["from"] = "User"
    flattened["instantiation"] = "true"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(flattened, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"output": str(output), "keys": len(flattened), "inherits": source_name}))


if __name__ == "__main__":
    main()
