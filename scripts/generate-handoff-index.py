#!/usr/bin/env python3
"""Generate the NX741J handoff inventory and human-readable indexes."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from datetime import datetime
from pathlib import Path
from typing import Any, Iterable


INVENTORY_NAME = "ARCHIVE-INVENTORY-2026-12-05.json"
INDEX_ZH_NAME = "ARCHIVE-INDEX-2026-12-05.zh-CN.md"
INDEX_EN_NAME = "ARCHIVE-INDEX-2026-12-05.md"

TASK_RE = re.compile(
    r"^\|\s*(NX-\d{3})\s*\|\s*(.*?)\s*\|\s*(.*?)\s*\|\s*(.*?)\s*\|\s*(.*?)\s*\|$"
)

PURPOSE_OVERRIDES = {
    "scripts/audit-firstboot-migration.sh": "只读审计首启迁移 sentinel、安装容器、lsd 建库与 SpringBoard 状态。",
    "scripts/audit-launchservices-records.py": "对照 LaunchServices csstore、IconState 和已安装 bundle。",
    "scripts/audit-system-app-trustcache.py": "检查 staged system app 主可执行文件是否命中 payload trust cache。",
    "scripts/build-and-test.sh": "Route A 的 kernel/payload/firmware 构建与 QEMU 启动门禁。",
    "scripts/build-proven-route.sh": "从固定输入构建已验证 Route A 根卷、payload 和启动镜像。",
    "scripts/check-wsl-env.sh": "检查 WSL CPU、内存、工具链、固件树、内核树和构建输入。",
    "scripts/generate-handoff-index.py": "扫描文档与脚本，生成 DeepSeek Harness 的 JSON/Markdown 归档索引。",
    "scripts/host/fastboot-boot-proven.ps1": "以 RAM-only `fastboot boot` 运行 Route A，不写 boot 分区。",
    "scripts/host/read-iosroot-extents-9008.ps1": "从 9008 只读回读固定 39 个根卷 extent。",
    "scripts/host/write-iosroot-extents-9008.ps1": "向固定 39 个 userdata extent 写根镜像，支持 UsbReadback 与 TargetSha 门禁。",
    "scripts/host/write-proven-route-9008.ps1": "写入历史已验证 Route A payload/boot 相关分区，必须显式指定目标。",
    "scripts/inspect-app-migration.py": "检查 staged app、容器和 MCM 迁移状态。",
    "scripts/prepare-system-app-migration.py": "构造受迁移门控的根卷状态，删除可重建数据库并恢复 build state。",
    "scripts/read-iosroot-device.ps1": "Android ADB 流式或 pull 回读根镜像，并强制整镜像 SHA-256。",
    "scripts/run-proven-loader-qemu.sh": "运行已验证 loader/payload/ADT/XNU 的 QEMU 入口测试。",
    "scripts/switch-route.sh": "整体切换 Route A 或 Route B 的 board、defconfig 与 XNU series。",
    "scripts/verify-app-installation.py": "对迁移门控根镜像执行 fail-closed 离线验收。",
    "scripts/write-iosroot-device.ps1": "Android ADB 暂存上传并用多线程 pinfile rawimport 写入根卷。",
    "scripts/with-postboot-root.sh": "在 WSL 中安全挂载 HFSX 镜像并执行只读检查。",
}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(8 * 1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def clean_text(value: str, limit: int = 180) -> str:
    value = re.sub(r"\s+", " ", value).strip()
    if len(value) > limit:
        value = value[: limit - 3].rstrip() + "..."
    return value


def first_heading(path: Path) -> str:
    if path.suffix.lower() not in {".md", ".txt"}:
        return path.name
    try:
        with path.open("r", encoding="utf-8", errors="replace") as handle:
            for _ in range(40):
                line = handle.readline()
                if not line:
                    break
                if line.startswith("# "):
                    return clean_text(line[2:], 140)
    except OSError:
        pass
    return path.stem


def script_header(path: Path) -> str:
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()[:35]
    except OSError:
        return ""

    comments: list[str] = []
    in_docstring = False
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith(("#!/", "# -*-", "# coding=")):
            if comments:
                break
            continue
        if line.startswith(('"""', "'''")):
            in_docstring = not in_docstring
            text = line[3:].strip()
            if text:
                comments.append(text)
            continue
        if in_docstring:
            comments.append(line)
            continue
        if line.startswith(("#", "//", "REM ")):
            text = re.sub(r"^(#|//|REM)\s?", "", line)
            if text and not text.startswith(("Copyright", "License", "SPDX")):
                comments.append(text)
            continue
        if comments:
            break
    return clean_text(" ".join(comments), 180)


def script_category(relpath: str) -> str:
    name = relpath.lower()
    if relpath.startswith("scripts/host/"):
        return "host / 9008 / fastboot"
    if "qemu" in name:
        return "QEMU"
    if any(token in name for token in ("migration", "launchservices", "trustcache", "macho", "dsc-")):
        return "iOS migration / analysis"
    if any(token in name for token in ("audit", "check", "verify", "inspect", "status", "diff")):
        return "audit / verification"
    if any(token in name for token in ("root", "hfs", "extent", "pinned", "pinfw", "userdata", "apfs", "storage", "ufs")):
        return "root / HFS / storage"
    if any(token in name for token in ("build", "package", "apply", "install", "patch", "sync", "stage", "assemble")):
        return "build / integration"
    if any(token in name for token in ("route", "wsl", "firmware", "loader", "payload", "adt", "dts", "dtb")):
        return "platform / route"
    return "utility / research"


def humanize_stem(path: Path) -> str:
    stem = path.stem.replace("-", " ").replace("_", " ")
    return clean_text(stem, 120)


def inventory_entry(root: Path, path: Path, kind: str) -> dict[str, Any]:
    relpath = path.relative_to(root).as_posix()
    if kind == "script":
        purpose = PURPOSE_OVERRIDES.get(relpath) or script_header(path) or humanize_stem(path)
        category = script_category(relpath)
    else:
        purpose = first_heading(path)
        category = path.parent.relative_to(root / "docs").as_posix()
        if category == ".":
            category = "top-level"
    return {
        "path": relpath,
        "absolute_path": str(path.resolve()),
        "kind": kind,
        "category": category,
        "purpose": purpose,
        "bytes": path.stat().st_size,
        "sha256": sha256_file(path),
    }


def scan_files(root: Path, directory: str, exclude_names: set[str]) -> list[dict[str, Any]]:
    base = root / directory
    entries: list[dict[str, Any]] = []
    for path in sorted(base.rglob("*")):
        if not path.is_file() or "__pycache__" in path.parts or path.name in exclude_names:
            continue
        if path.suffix.lower() == ".pyc":
            continue
        entries.append(inventory_entry(root, path, "script" if directory == "scripts" else "doc"))
    return entries


def parse_tasks(root: Path) -> list[dict[str, str]]:
    ledger = root / "docs" / "TASKS-AND-ISSUES.md"
    tasks: list[dict[str, str]] = []
    for line in ledger.read_text(encoding="utf-8").splitlines():
        match = TASK_RE.match(line)
        if not match:
            continue
        task_id, item, status, evidence, remaining = match.groups()
        tasks.append(
            {
                "id": task_id,
                "item": item,
                "status": status,
                "evidence": evidence,
                "remaining": remaining,
            }
        )
    if len(tasks) != 23:
        raise RuntimeError(f"expected 23 NX task rows, found {len(tasks)}")
    return tasks


def doc_rows(entries: Iterable[dict[str, Any]]) -> list[str]:
    rows = [
        "| Path | Category | Purpose / title | Bytes | SHA-256 |",
        "|---|---|---|---:|---|",
    ]
    for entry in entries:
        rows.append(
            f"| [{entry['path']}](../{entry['path']}) | {entry['category']} | "
            f"{entry['purpose'].replace('|', '/')} | {entry['bytes']:,} | `{entry['sha256']}` |"
        )
    return rows


def script_rows(entries: Iterable[dict[str, Any]]) -> list[str]:
    rows = [
        "| Script | Category | Purpose | Bytes | SHA-256 |",
        "|---|---|---|---:|---|",
    ]
    for entry in entries:
        rows.append(
            f"| [{entry['path']}](../{entry['path']}) | {entry['category']} | "
            f"{entry['purpose'].replace('|', '/')} | {entry['bytes']:,} | `{entry['sha256']}` |"
        )
    return rows


def write_indexes(
    root: Path,
    generated_at: str,
    tasks: list[dict[str, str]],
    docs: list[dict[str, Any]],
    scripts: list[dict[str, Any]],
) -> None:
    docs_dir = root / "docs"
    common_header_zh = [
        "# NX741J 文档与脚本归档索引（2026-12-05）",
        "",
        f"生成时间：`{generated_at}`",
        "",
        "本索引由 `scripts/generate-handoff-index.py` 自动生成。它覆盖仓库 `docs/` 中",
        "除本生成器三个输出文件以外的文档，以及 `scripts/` 中的全部源文件（不含",
        "`__pycache__/` 与 `.pyc` 编译缓存），记录绝对路径、类别、用途摘要、大小和",
        "SHA-256。三个输出文件自身见其路径和 Git 状态。",
        "大型根镜像、IPSW、完整 9008 报告和构建产物不进入 Git，由交接文档按绝对路径",
        "与哈希引用。",
        "",
        f"- 文档文件：**{len(docs)}**",
        f"- 脚本文件：**{len(scripts)}**",
        f"- 当前任务：**{len(tasks)}**",
        "",
        "机器可读清单：`docs/ARCHIVE-INVENTORY-2026-12-05.json`。",
        "",
        "## 当前任务快照",
        "",
        "| ID | Status | Task |",
        "|---|---|---|",
    ]
    for task in tasks:
        common_header_zh.append(f"| {task['id']} | {task['status']} | {task['item']} |")
    common_header_zh.extend(["", "## 文档清单", ""])
    (docs_dir / INDEX_ZH_NAME).write_text(
        "\n".join(common_header_zh + doc_rows(docs) + ["", "## 脚本清单", ""] + script_rows(scripts) + [""]),
        encoding="utf-8",
        newline="\n",
    )

    lines_en = [
        "# NX741J document and script archive index (2026-12-05)",
        "",
        f"Generated: `{generated_at}`",
        "",
        "Generated by `scripts/generate-handoff-index.py`. It covers every file under",
        "`docs/` except the generator's three outputs, plus every source file under",
        "`scripts/` (excluding `__pycache__/` and `.pyc` build caches), with absolute",
        "path, category, purpose summary, byte size, and SHA-256. The",
        "outputs themselves are visible through their paths and Git status. Large root",
        "images, IPSWs, full 9008 reports, and build products stay outside Git and are",
        "referenced by absolute path and hash in the handoff brief.",
        "",
        f"- Document files: **{len(docs)}**",
        f"- Script files: **{len(scripts)}**",
        f"- Current task rows: **{len(tasks)}**",
        "",
        "Machine-readable inventory: `docs/ARCHIVE-INVENTORY-2026-12-05.json`.",
        "",
        "## Current task snapshot",
        "",
        "| ID | Status | Task |",
        "|---|---|---|",
    ]
    for task in tasks:
        lines_en.append(f"| {task['id']} | {task['status']} | {task['item']} |")
    lines_en.extend(["", "## Documents", ""])
    en_doc_rows = [
        "| Path | Category | Purpose / title | Bytes | SHA-256 |",
        "|---|---|---|---:|---|",
    ]
    for entry in docs:
        en_doc_rows.append(
            f"| [{entry['path']}](../{entry['path']}) | {entry['category']} | "
            f"{entry['purpose'].replace('|', '/')} | {entry['bytes']:,} | `{entry['sha256']}` |"
        )
    en_script_rows = [
        "| Script | Category | Purpose | Bytes | SHA-256 |",
        "|---|---|---|---:|---|",
    ]
    for entry in scripts:
        en_script_rows.append(
            f"| [{entry['path']}](../{entry['path']}) | {entry['category']} | "
            f"{entry['purpose'].replace('|', '/')} | {entry['bytes']:,} | `{entry['sha256']}` |"
        )
    (docs_dir / INDEX_EN_NAME).write_text(
        "\n".join(lines_en + en_doc_rows + ["", "## Scripts", ""] + en_script_rows + [""]),
        encoding="utf-8",
        newline="\n",
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    root = args.repo.resolve()

    generated_names = {INVENTORY_NAME, INDEX_ZH_NAME, INDEX_EN_NAME}
    docs = scan_files(root, "docs", generated_names)
    scripts = scan_files(root, "scripts", set())
    tasks = parse_tasks(root)
    generated_at = datetime.now().astimezone().isoformat(timespec="seconds")

    payload = {
        "schema_version": 1,
        "generated_at": generated_at,
        "repository": str(root),
        "branch": "main",
        "github_branch": "unixnu-nx741j",
        "canonical_task_ledger": "docs/TASKS-AND-ISSUES.zh-CN.md",
        "handoff_zh": "docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md",
        "handoff_en": "docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md",
        "counts": {"tasks": len(tasks), "docs": len(docs), "scripts": len(scripts)},
        "tasks": tasks,
        "documents": docs,
        "scripts": scripts,
        "notes": [
            "Large images, IPSWs, complete reports, and build products are intentionally excluded.",
            "The authoritative task ledger is docs/TASKS-AND-ISSUES.zh-CN.md; docs/TASKS-AND-ISSUES.md mirrors it in English.",
            "Run this generator again after changing docs or scripts.",
        ],
    }
    inventory_path = root / "docs" / INVENTORY_NAME
    inventory_path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    write_indexes(root, generated_at, tasks, docs, scripts)
    print(
        f"generated {inventory_path} "
        f"({len(docs)} docs, {len(scripts)} scripts, {len(tasks)} tasks)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
