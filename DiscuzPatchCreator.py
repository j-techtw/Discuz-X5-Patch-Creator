#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# 修改人：森琳科技

import argparse
import datetime
import hashlib
import os
import re
import shutil
import sys
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path


UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"


def get_final_filename(final_uri: str, fallback: str) -> str:
    try:
        parsed = urllib.parse.urlparse(final_uri)
        qs = urllib.parse.parse_qs(parsed.query)
        if "attname" in qs and qs["attname"]:
            name = urllib.parse.unquote(qs["attname"][0])
            if name:
                return os.path.basename(name)
        seg = parsed.path.rstrip("/").split("/")[-1]
        if seg and seg.endswith(".zip"):
            return seg
    except Exception:
        pass
    return fallback


def download_file(url: str, label: str, cache_dir: Path) -> tuple[Path, str]:
    print(f"下載[{label}]: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            final_uri = resp.geturl()
            name = get_final_filename(final_uri, "download.zip")
            name = re.sub(r'[<>:"/\\|?*]', "_", name)
            if not name.endswith(".zip"):
                name += ".zip"
            dest = cache_dir / name
            if dest.exists():
                print(f"  已存在: {name} ，跳過下載")
            else:
                with open(dest, "wb") as f:
                    shutil.copyfileobj(resp, f, length=65536)
                size_mb = round(dest.stat().st_size / (1024 * 1024), 2)
                print(f"  已保存: {name}  ({size_mb} MB)")
            return dest, name
    except Exception as e:
        raise RuntimeError(f"下載失敗: {url}\n  {e}") from e


def expand_to(zip_path: Path, dest: Path) -> None:
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True, exist_ok=True)
    print(f"解壓: {zip_path} -> {dest}")
    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(dest)


def get_content_root(directory: Path) -> Path:
    items = [p for p in directory.iterdir() if p.name != "__MACOSX"]
    if len(items) == 1 and items[0].is_dir():
        return items[0]
    return directory


def get_file_map(root: Path) -> dict[str, str]:
    file_map: dict[str, str] = {}
    for path in root.rglob("*"):
        if path.is_file():
            rel = path.relative_to(root).as_posix()
            h = hashlib.md5()
            with open(path, "rb") as f:
                for chunk in iter(lambda: f.read(65536), b""):
                    h.update(chunk)
            file_map[rel] = h.hexdigest()
    return file_map


def main() -> int:
    parser = argparse.ArgumentParser(description="Discuz! X 補丁產生工具（macOS 版）")
    parser.add_argument("--old-url", "-OldUrl", default="", help="舊版本 ZIP 下載網址")
    parser.add_argument("--new-url", "-NewUrl", default="", help="新版本 ZIP 下載網址")
    parser.add_argument("--keep-work", "-KeepWork", action="store_true", help="保留暫存工作目錄")
    args = parser.parse_args()

    print("Discuz! X 補丁產生工具 V1.0（macOS）")
    print("-------------------------------------------------------------------")
    print()
    print("請使用瀏覽器開啟 https://gitee.com/Discuz/DiscuzX/attach_files，複製所需版本的下載網址。")
    print()

    script_dir = Path(__file__).resolve().parent
    cache_dir = script_dir / "_cache"
    work_dir = script_dir / "_work"
    patch_dir = script_dir / "_patch"

    old_url = args.old_url.strip()
    new_url = args.new_url.strip()

    while not old_url:
        old_url = input("請輸入【舊版本】的 ZIP 下載網址：").strip()
    while not new_url:
        new_url = input("請輸入【新版本】的 ZIP 下載網址：").strip()

    print()
    print("下載來源：")
    print(f"  舊版本（起始）：{old_url}")
    print(f"  新版本（目標）：{new_url}")
    print()

    cache_dir.mkdir(parents=True, exist_ok=True)

    try:
        old_zip, old_name = download_file(old_url, "舊版本", cache_dir)
        new_zip, new_name = download_file(new_url, "新版本", cache_dir)

        old_work = work_dir / "old"
        new_work = work_dir / "new"
        expand_to(old_zip, old_work)
        expand_to(new_zip, new_work)

        old_root = get_content_root(old_work)
        new_root = get_content_root(new_work)

        print("正在計算檔案雜湊值……")
        old_map = get_file_map(old_root)
        new_map = get_file_map(new_root)
        print(f"  舊版本檔案數：{len(old_map)}   新版本檔案數：{len(new_map)}")

        if patch_dir.exists():
            shutil.rmtree(patch_dir)
        patch_dir.mkdir(parents=True, exist_ok=True)

        added = [k for k in new_map if k not in old_map]
        changed = [k for k in new_map if k in old_map and old_map[k] != new_map[k]]
        deleted = [k for k in old_map if k not in new_map]

        print(f"  新增：{len(added)}   變更：{len(changed)}   刪除：{len(deleted)}")

        for rel in added + changed:
            src = new_root / rel
            dst = patch_dir / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)

        if deleted:
            deleted_txt = patch_dir / "deleted_files.txt"
            deleted_txt.write_text("\n".join(sorted(deleted)) + "\n", encoding="utf-8")

        now_str = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        info = (
            f"DiscuzX 補丁包\n"
            f"產生時間     ：{now_str}\n"
            f"舊版本檔案   ：{old_name}\n"
            f"新版本檔案   ：{new_name}\n"
            f"舊版本網址   ：{old_url}\n"
            f"新版本網址   ：{new_url}\n"
            f"新增檔案     ：{len(added)}\n"
            f"變更檔案     ：{len(changed)}\n"
            f"刪除檔案     ：{len(deleted)}\n\n"
            f"套用方式：\n"
            f"  1. 將本補丁中除 deleted_files.txt 和 patch_info.txt 以外的所有檔案，依相同目錄結構覆寫至 Discuz! 站台根目錄。\n"
            f"  2. 若有 deleted_files.txt，請依其中的相對路徑（UTF-8）刪除對應檔案。\n"
            f"  3. 操作前請先備份站台檔案與資料庫。\n"
        )
        (patch_dir / "patch_info.txt").write_text(info, encoding="utf-8")

        old_label = Path(old_name).stem
        new_label = Path(new_name).stem
        out_zip = script_dir / f"patch_{old_label}_to_{new_label}.zip"
        if out_zip.exists():
            out_zip.unlink()

        print(f"正在產生補丁包：{out_zip}")
        with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for file_path in patch_dir.rglob("*"):
                if file_path.is_file():
                    zf.write(file_path, file_path.relative_to(patch_dir))

        if not args.keep_work and work_dir.exists():
            shutil.rmtree(work_dir, ignore_errors=True)

        size_mb = round(out_zip.stat().st_size / (1024 * 1024), 2)
        print()
        print("[完成] 補丁包已產生：")
        print(f"   {out_zip}")
        print(f"   檔案大小：{size_mb} MB")
        print(f"   新增 {len(added)}／變更 {len(changed)}／刪除 {len(deleted)} 個檔案")
        return 0
    except Exception as e:
        print()
        print(f"[錯誤] 處理失敗：{e}")
        print("請依照上述提示檢查後重新執行。")
        return 1


if __name__ == "__main__":
    sys.exit(main())
