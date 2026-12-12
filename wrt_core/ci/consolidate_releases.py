#!/usr/bin/env python3
"""把「一次构建一个 Release」的旧格式产物合并为 <品牌型号>-<YYYYMMDD> 日聚合 Release。

同一天、同一品牌型号的所有固件文件会堆进同一个 Release 的 Assets；旧格式
Release 可通过 --delete-old 在资产迁移成功后删除（含 tag），从而不再出现在
Releases 页面的 "On this page" 目录里。

默认 dry-run，只打印计划；加 --apply 才执行写操作。
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NAMING = ROOT / "wrt_core" / "ci" / "firmware_naming.sh"
BODY = ROOT / "wrt_core" / "ci" / "release_body.txt"
MODELS = (
    "S20P-WIFI-YES",
    "S20P-WIFI-OPEN",
    "jdcloud_ipq60xx_libwrt",
    "jdcloud_ipq60xx_immwrt_honk",
)
GH = os.environ.get("GH_CLI", "gh")


def brands():
    # 从单一映射源 firmware_naming.sh 的 firmware_brand() 中解析品牌型号，
    # 纯文本读取即可，避免依赖 bash（Windows 本地也能直接运行）。
    text = NAMING.read_text(encoding="utf-8")
    body = text.split("firmware_brand()", 1)[-1].split("\n}", 1)[0]
    found = set(re.findall(r'printf\s+\'%s\\n\'\s+"([^"]+)"', body))
    if not found:
        raise RuntimeError(f"无法从 {NAMING} 解析品牌型号映射")
    return sorted(found)


def gh(*args, check=True, capture=True):
    cmd = [GH, "release", *args]
    if REPO:
        cmd += ["--repo", REPO]
    p = subprocess.run(cmd, text=True, capture_output=capture)
    if check and p.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd)} failed: {p.stderr.strip() or p.stdout.strip()}")
    return p


def list_releases():
    out = subprocess.check_output(
        [GH, "release", "list", "--limit", "100", "--json", "tagName,publishedAt"]
        + (["--repo", REPO] if REPO else []),
        text=True,
    )
    import json
    return json.loads(out or "[]")


def asset_map(tag):
    p = gh("view", tag, "--json", "assets", "--jq", ".assets[] | [.name, .size] | @tsv", check=False)
    out = {}
    if p.returncode == 0:
        for line in p.stdout.splitlines():
            parts = line.split("\t")
            if len(parts) == 2 and parts[0]:
                out[parts[0]] = int(parts[1])
    return out


def wanted(name):
    if name.startswith("Source code"):
        return False
    # 上游 ATF 的全系列 UART 救砖 BL2 是构建副产物，不进日聚合 Release；
    # 精简后保留的那个 mt7986-uartboot-bl2 例外。
    if "bl2" in name.lower() and "uartboot-bl2" not in name:
        return False
    return True


def main():
    global REPO
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default=os.environ.get("GH_REPO", ""))
    ap.add_argument("--apply", action="store_true", help="执行写操作（默认 dry-run）")
    ap.add_argument("--delete-old", action="store_true", help="资产迁移成功后删除旧格式 Release 与 tag")
    ap.add_argument("--work-dir", default="", help="复用已有的下载缓存目录（断点续跑）")
    ap.add_argument("--keep-work", action="store_true", help="完成后保留下载缓存目录")
    args = ap.parse_args()
    REPO = args.repo

    brand_list = brands()
    new_fmt = re.compile(r"^(" + "|".join(map(re.escape, brand_list)) + r")-(\d{8})$")
    old_fmt = re.compile(r"^(" + "|".join(map(re.escape, brand_list)) + r")-(.+)-(\d{8})-([A-Za-z0-9._-]+)$")

    releases = list_releases()
    existing = {r["tagName"] for r in releases}
    groups = {}
    for r in releases:
        tag = r["tagName"]
        m = old_fmt.match(tag)
        if m:
            groups.setdefault(f"{m.group(1)}-{m.group(3)}", []).append(tag)
        elif new_fmt.match(tag):
            groups.setdefault(tag, [])

    print(f"品牌型号: {', '.join(brand_list)}")
    print(f"现有 Release: {len(existing)}  日聚合目标: {len(groups)}")
    if not groups:
        print("无需处理。")
        return 0

    body_text = BODY.read_text(encoding="utf-8") if BODY.is_file() else "云编译发布\n"
    work = Path(args.work_dir) if args.work_dir else Path(tempfile.mkdtemp(prefix="consolidate-releases-"))
    work.mkdir(parents=True, exist_ok=True)
    try:
        for target in sorted(groups):
            old_tags = sorted(groups[target])
            print(f"\n=== {target} ===")
            print(f"  旧格式 Release: {old_tags or '无'}")
            files = []
            for tag in old_tags:
                assets = {n: s for n, s in asset_map(tag).items() if wanted(n)}
                names = sorted(assets)
                print(f"  {tag}: 迁移 {len(names)} 个资产")
                for n in names:
                    if n not in files:
                        files.append(n)
                if not args.apply or not names:
                    continue
                d = work / tag
                d.mkdir(parents=True, exist_ok=True)
                # 断点续跑：已下载且大小一致的资产不重复下载。
                missing = [n for n in names if not (d / n).is_file() or (d / n).stat().st_size != assets[n]]
                for n in missing:
                    # gh release download 不带 --clobber 会跳过同名文件，先删掉残缺缓存。
                    (d / n).unlink(missing_ok=True)
                if missing:
                    print(f"    下载 {len(missing)} 个资产（跳过 {len(names) - len(missing)} 个已缓存）")
                    cmd = ["download", tag, "--dir", str(d)]
                    for n in missing:
                        cmd += ["--pattern", n]
                    gh(*cmd)
                for n in names:
                    p = d / n
                    if not p.is_file() or p.stat().st_size != assets[n]:
                        raise RuntimeError(f"资产下载缺失或大小不符: {tag}/{n}")
            # 已聚合目标中已有的同名资产无需重复上传。
            already = set(asset_map(target)) if target in existing else set()
            todo = [n for n in files if n not in already]
            print(f"  需上传: {len(todo)} 个（目标已有 {len(already)} 个）")
            if not args.apply:
                for n in todo:
                    print(f"    + {n}")
                if args.delete_old:
                    for tag in old_tags:
                        print(f"    - 删除旧 Release {tag}")
                continue

            if target not in existing:
                body_file = work / f"{target}.body"
                body_file.write_text(body_text, encoding="utf-8")
                gh("create", target, "--title", target, "--notes-file", str(body_file))
                existing.add(target)
            else:
                body_file = work / f"{target}.body"
                body_file.write_text(body_text, encoding="utf-8")
                gh("edit", target, "--notes-file", str(body_file))

            if todo:
                paths = []
                for n in todo:
                    for tag in old_tags:
                        p = work / tag / n
                        if p.is_file():
                            paths.append(str(p))
                            break
                missing = [n for n in todo if not any(Path(p).name == n for p in paths)]
                if missing:
                    raise RuntimeError(f"缺少待上传资产: {missing}")
                gh("upload", target, *paths, "--clobber")
                print(f"  已上传 {len(paths)} 个资产到 {target}")

            if args.delete_old:
                for tag in old_tags:
                    gh("delete", tag, "--cleanup-tag", "--yes")
                    print(f"  已删除旧 Release {tag}")
    finally:
        # 只在自动创建的临时目录上清理；--work-dir 指定的缓存由调用方管理。
        if args.apply and not args.keep_work and not args.work_dir:
            shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    if hasattr(sys.stderr, "reconfigure"):
        sys.stderr.reconfigure(encoding="utf-8")
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"错误: {exc}", file=sys.stderr)
        sys.exit(1)
