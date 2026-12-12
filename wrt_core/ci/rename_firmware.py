#!/usr/bin/env python3
"""Rename collected firmware artifacts to <prefix>-<type-suffix>.<ext>.

The prefix is produced by firmware_naming.sh, e.g.
LongWu-S20P-ImmortalWrt-Closed-20261211-42. Upstream image type markers
(squashfs-sysupgrade / factory / fip / ...) are preserved so that multiple
images from one build stay distinguishable.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

# Longest extensions first so *.img.gz / *.tar.gz keep both parts.
EXTENSIONS = (
    ".img.gz", ".tar.gz", ".bin", ".itb", ".fip", ".ubi",
    ".manifest", ".json", ".txt", ".gz",
)

# Longest markers first: "squashfs-sysupgrade" must win over "sysupgrade".
TYPE_MARKERS = tuple(
    sorted(
        (
            "squashfs-sysupgrade", "squashfs-factory", "initramfs-kernel",
            "initramfs-recovery", "squashfs-rootfs", "combined-efi",
            "combined", "preloader", "sha256sums", "initramfs", "sysupgrade",
            "factory", "sdcard", "rootfs", "kernel", "uartboot-bl2", "ext4",
            "bl2", "fip", "ubi", "manifest",
        ),
        key=len,
        reverse=True,
    )
)


def split_extension(name: str) -> tuple[str, str]:
    lowered = name.lower()
    for ext in EXTENSIONS:
        if lowered.endswith(ext):
            return name[: -len(ext)], name[-len(ext) :]
    return name, ""


def suffix_for(name: str) -> str:
    if name.lower() == "packages.manifest":
        return "packages.manifest"
    stem, ext = split_extension(name)
    lowered = stem.lower()
    for marker in TYPE_MARKERS:
        matches = list(re.finditer(r"(?:^|-)" + re.escape(marker) + r"(?=$|-)", lowered))
        if matches:
            return stem[matches[-1].start() :].lstrip("-") + ext
    # A bare device manifest has no image marker; keep just the extension.
    if ext.lower() == ".manifest":
        return ext
    tail = stem.rsplit("-", 1)[-1] or "firmware"
    return tail + ext


def target_name(name: str, prefix: str) -> str:
    suffix = suffix_for(name)
    if suffix.startswith("."):
        return prefix + suffix
    return f"{prefix}-{suffix}"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("firmware_dir", type=pathlib.Path)
    parser.add_argument("prefix")
    args = parser.parse_args()

    directory: pathlib.Path = args.firmware_dir
    prefix: str = args.prefix
    if not directory.is_dir():
        print(f"Error: firmware directory not found: {directory}", file=sys.stderr)
        return 1
    if not re.fullmatch(r"[A-Za-z0-9._-]+", prefix):
        print(f"Error: invalid firmware prefix: {prefix}", file=sys.stderr)
        return 1

    files = sorted(f for f in directory.iterdir() if f.is_file())
    if not files:
        print(f"Error: no firmware files in {directory}", file=sys.stderr)
        return 1

    planned: dict[str, str] = {}
    used: set[str] = set()
    for source in files:
        # Idempotent: skip artifacts already renamed with this prefix.
        if source.name.startswith(prefix + "-") or source.name.startswith(prefix + "."):
            continue
        destination = target_name(source.name, prefix)
        if destination in used:
            stem, ext = split_extension(destination)
            index = 2
            while f"{stem}-{index}{ext}" in used:
                index += 1
            destination = f"{stem}-{index}{ext}"
        used.add(destination)
        planned[source.name] = destination

    for source_name, destination in planned.items():
        source = directory / source_name
        target = directory / destination
        if target.exists() and target != source:
            print(f"Error: target already exists: {destination}", file=sys.stderr)
            return 1
        source.rename(target)
        print(f"{source_name} -> {destination}")

    print(f"Renamed {len(planned)} artifact(s) with prefix {prefix}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
