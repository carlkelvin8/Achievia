"""Verify offline Mother Notes source and private-copy bytes before cutover.

Input is the CSV export of inventory_mother_notes_sources.sql. Recovered
sources retain source_path layout; staged private copies use
modules/<module_id>/<asset_kind>/<filename> layout.
This script is read-only and never contacts Supabase.
"""

import argparse
import csv
import hashlib
import json
from pathlib import Path, PurePosixPath


def checked_path(root: Path, source_path: str) -> Path:
    path = PurePosixPath(source_path)
    if not source_path or path.is_absolute() or any(
        part in ("", ".", "..") for part in path.parts
    ) or "\\" in source_path or ":" in source_path:
        raise ValueError(f"unsafe source path: {source_path!r}")
    resolved_root = root.resolve(strict=True)
    resolved = resolved_root.joinpath(*path.parts).resolve(strict=True)
    if not resolved.is_relative_to(resolved_root) or not resolved.is_file():
        raise ValueError(f"source path escapes root or is not a file: {source_path!r}")
    return resolved


def digest(path: Path) -> tuple[int, str]:
    hasher = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            size += len(chunk)
            hasher.update(chunk)
    if size == 0:
        raise ValueError(f"empty asset: {path}")
    return size, hasher.hexdigest()


def verify(inventory: Path, source_root: Path, private_root: Path,
           expected_count: int) -> list[dict]:
    manifest = []
    seen = set()
    with inventory.open("r", encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            module_id = int(row["module_id"])
            kind = row["asset_kind"]
            if module_id <= 0 or kind not in ("file", "image"):
                raise ValueError(f"invalid module/kind: {module_id}/{kind}")
            key = (module_id, kind)
            if key in seen:
                raise ValueError(f"duplicate asset reference: {key}")
            seen.add(key)
            path = row["source_path"]
            source = checked_path(source_root, path)
            private_path = f"modules/{module_id}/{kind}/{PurePosixPath(path).name}"
            private = checked_path(private_root, private_path)
            source_size, source_hash = digest(source)
            private_size, private_hash = digest(private)
            if (source_size, source_hash) != (private_size, private_hash):
                raise ValueError(f"copy mismatch: {module_id}/{kind}")
            metadata_size = (row.get("exact_size_bytes") or "").strip()
            if metadata_size and int(metadata_size) != source_size:
                raise ValueError(f"Storage metadata size mismatch: {module_id}/{kind}")
            manifest.append({
                "module_id": module_id,
                "asset_kind": kind,
                "source_path": path,
                "private_path": private_path,
                "byte_size": source_size,
                "content_sha256": source_hash,
            })
    if len(manifest) != expected_count:
        raise ValueError(f"expected {expected_count} references, got {len(manifest)}")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inventory", type=Path)
    parser.add_argument("source_root", type=Path)
    parser.add_argument("private_root", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--expected-count", type=int, required=True)
    args = parser.parse_args()
    if args.expected_count <= 0:
        parser.error("--expected-count must be positive")
    result = verify(args.inventory, args.source_root, args.private_root,
                    args.expected_count)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"Verified {len(result)} byte-identical nonempty source/private pairs")


if __name__ == "__main__":
    main()
