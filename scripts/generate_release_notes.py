#!/usr/bin/env python3
"""Generate structured Traditional Chinese GitHub Release Notes from Git commits."""

from __future__ import annotations

import argparse
import difflib
import pathlib
import re
import subprocess
import sys
from dataclasses import dataclass, field


SEMVER_RE = re.compile(
    r"^v?(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)(?:-(?P<pre>[0-9A-Za-z.-]+))?$"
)
CONVENTIONAL_RE = re.compile(
    r"^(?P<type>feat|fix|perf|refactor|style|docs|ci|build|chore|test)"
    r"(?:\((?P<scope>[^)]+)\))?(?P<breaking>!)?:[ \t]*(?P<subject>.+)$",
    re.IGNORECASE,
)
BULLET_RE = re.compile(r"^\s*(?:[-*•]|\d+\.)\s+(.+)$")
NOISE_SUBJECT_RE = re.compile(
    r"^(?:initial commit|merge\b|chore\(appcast\):)",
    re.IGNORECASE,
)


@dataclass
class CommitEntry:
    sha: str
    subject: str
    body: str
    ctype: str
    scope: str
    breaking: bool
    title: str
    bullets: list[str] = field(default_factory=list)


def run_git(*args: str, check: bool = False, strip: bool = True) -> str:
    proc = subprocess.run(
        ["git", *args],
        capture_output=True,
        text=True,
        check=check,
    )
    if proc.returncode != 0:
        return ""
    return proc.stdout.strip() if strip else proc.stdout


def semver_key(tag: str) -> tuple[int, int, int, int, str] | None:
    m = SEMVER_RE.match(tag.strip())
    if not m:
        return None
    pre = m.group("pre")
    # Stable release sorts higher than prerelease of same version
    return (
        int(m.group("major")),
        int(m.group("minor")),
        int(m.group("patch")),
        1 if pre is None else 0,
        pre or "",
    )


def find_previous_tag(release_tag: str, rev: str) -> str:
    # 1. Nearest reachable ancestor tag before rev
    ancestor_tag = run_git("describe", "--tags", "--abbrev=0", f"{rev}^")
    if ancestor_tag and ancestor_tag != release_tag:
        return ancestor_tag

    # 2. Fallback: latest SemVer tag strictly lower than release_tag
    target_key = semver_key(release_tag)
    all_tags = [t for t in run_git("tag", "-l", "v*").splitlines() if t.strip()]
    candidates: list[tuple[tuple[int, int, int, int, str], str]] = []
    for tag in all_tags:
        if tag == release_tag:
            continue
        key = semver_key(tag)
        if key is None:
            continue
        if target_key is None or key < target_key:
            candidates.append((key, tag))

    if not candidates:
        return ""
    candidates.sort(key=lambda item: item[0], reverse=True)
    return candidates[0][1]


def is_ancestor(older: str, newer: str) -> bool:
    proc = subprocess.run(
        ["git", "merge-base", "--is-ancestor", older, newer],
        capture_output=True,
    )
    return proc.returncode == 0


def read_commits(rev: str, prev_tag: str) -> list[CommitEntry]:
    sep_rec = "\x1e"
    sep_fld = "\x1f"
    fmt = f"%H{sep_fld}%ct{sep_fld}%s{sep_fld}%b{sep_rec}"

    stop_subject = ""
    stop_timestamp: int | None = None

    if prev_tag and is_ancestor(prev_tag, rev):
        raw = run_git("log", "--no-merges", f"--format={fmt}", f"{prev_tag}..{rev}", strip=False)
    else:
        raw = run_git("log", "--no-merges", f"--format={fmt}", rev, strip=False)
        if prev_tag:
            stop_subject = run_git("show", "-s", "--format=%s", prev_tag)
            ts_str = run_git("show", "-s", "--format=%ct", prev_tag)
            if ts_str.isdigit():
                stop_timestamp = int(ts_str)

    entries: list[CommitEntry] = []
    for record in raw.split(sep_rec):
        record = record.strip("\r\n")
        if not record:
            continue
        parts = record.split(sep_fld)
        if len(parts) < 4:
            continue
        sha, ts_raw, subject, body = parts[0], parts[1], parts[2].strip(), parts[3].strip()
        ts = int(ts_raw) if ts_raw.isdigit() else None

        if prev_tag and not is_ancestor(prev_tag, rev):
            if stop_subject:
                if subject == stop_subject or difflib.SequenceMatcher(None, subject, stop_subject).ratio() >= 0.70:
                    break
            if stop_timestamp is not None and ts is not None and ts <= stop_timestamp:
                break

        if not subject or NOISE_SUBJECT_RE.match(subject):
            continue

        m = CONVENTIONAL_RE.match(subject)
        if m:
            ctype = m.group("type").lower()
            scope = (m.group("scope") or "").strip()
            breaking = bool(m.group("breaking")) or ("BREAKING CHANGE:" in body)
            title = m.group("subject").strip()
        else:
            ctype = "other"
            scope = ""
            breaking = "BREAKING CHANGE:" in body
            title = subject

        bullets: list[str] = []
        for line in body.splitlines():
            bm = BULLET_RE.match(line)
            if bm:
                text = bm.group(1).strip()
                if text and text not in bullets:
                    bullets.append(text)

        entries.append(
            CommitEntry(
                sha=sha[:7],
                subject=subject,
                body=body,
                ctype=ctype,
                scope=scope,
                breaking=breaking,
                title=title,
                bullets=bullets,
            )
        )

    return entries


def format_entry(entry: CommitEntry) -> list[str]:
    if entry.bullets:
        lines = [f"- **{entry.title}**"]
        for b in entry.bullets:
            lines.append(f"  - {b}")
        return lines
    return [f"- {entry.title}"]


def build_release_notes(
    tag: str,
    version: str,
    build_number: str,
    asset_name: str,
    zip_name: str,
    sha256_line: str,
    repo: str,
    rev: str,
    prev_tag: str,
) -> str:
    resolved_prev = prev_tag or find_previous_tag(tag, rev)
    commits = read_commits(rev=rev, prev_tag=resolved_prev)

    sections: dict[str, list[CommitEntry]] = {
        "breaking": [],
        "feat": [],
        "fix": [],
        "improve": [],
        "other": [],
    }

    for entry in commits:
        if entry.breaking:
            sections["breaking"].append(entry)
        if entry.ctype == "feat":
            sections["feat"].append(entry)
        elif entry.ctype == "fix":
            sections["fix"].append(entry)
        elif entry.ctype in {"perf", "refactor", "style"}:
            sections["improve"].append(entry)
        else:
            sections["other"].append(entry)

    out: list[str] = [f"## GQuota {tag} 更新摘要", ""]

    section_defs = [
        ("breaking", "### ⚠️ 重大變更"),
        ("feat", "### ✨ 新增功能與特色"),
        ("fix", "### 🐛 問題修復"),
        ("improve", "### ⚡ 效能與體驗改進"),
        ("other", "### 🔧 建置與維護"),
    ]

    has_any_section = False
    for key, heading in section_defs:
        items = sections[key]
        if not items:
            continue
        has_any_section = True
        out.append(heading)
        for item in items:
            out.extend(format_entry(item))
        out.append("")

    if not has_any_section:
        out.append("### ✨ 版本更新")
        out.append(f"- 發布 GQuota {tag} 穩定版本。")
        out.append("")

    out.extend(
        [
            "### 📦 安裝與校驗",
            f"- 下載 `{asset_name}`，打開後將 `GQuota.app` 拖曳至 `Applications` 資料夾即可（`{zip_name}` 供 Sparkle 2 軟體內自動更新使用）。",
            f"- 版本：`{version}` (Build `{build_number}`)",
            f"- SHA-256：`{sha256_line}`",
            "",
        ]
    )

    if repo:
        if resolved_prev:
            out.append(f"**Full Changelog**: https://github.com/{repo}/compare/{resolved_prev}...{tag}")
        else:
            out.append(f"**Full Changelog**: https://github.com/{repo}/commits/{tag}")

    return "\n".join(out).rstrip() + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate structured GitHub Release Notes.")
    parser.add_argument("--tag", required=True, help="Release tag (e.g. v2.0.0)")
    parser.add_argument("--version", required=True, help="Marketing version (e.g. 2.0.0)")
    parser.add_argument("--build", required=True, help="Build number (e.g. 3)")
    parser.add_argument("--asset-name", required=True, help="DMG filename")
    parser.add_argument("--zip-name", required=True, help="Sparkle ZIP filename")
    parser.add_argument("--sha256-line", required=True, help="Contents of .sha256 file")
    parser.add_argument("--repo", default="", help="GitHub repository (owner/name)")
    parser.add_argument("--rev", default="HEAD", help="Git revision to inspect (default: HEAD)")
    parser.add_argument("--prev-tag", default="", help="Optional previous release tag")
    parser.add_argument("--output", default="", help="Optional output markdown path")
    args = parser.parse_args()

    notes = build_release_notes(
        tag=args.tag,
        version=args.version,
        build_number=args.build,
        asset_name=args.asset_name,
        zip_name=args.zip_name,
        sha256_line=args.sha256_line,
        repo=args.repo,
        rev=args.rev,
        prev_tag=args.prev_tag,
    )

    if args.output:
        pathlib.Path(args.output).write_text(notes, encoding="utf-8")
    else:
        sys.stdout.write(notes)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
