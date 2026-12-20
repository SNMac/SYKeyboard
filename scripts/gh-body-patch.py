#!/usr/bin/env python3
"""PR·이슈 본문의 일부만 바꿔 올린다.

본문을 통째로 다시 쓰면 웹에서 넣은 스크린샷 같은 내용이 사라진다. 이 도구는 지금 올라가 있는 본문을 받아
지정한 부분만 바꾸고, 바뀐 곳을 diff로 보여 준 뒤 올린다.

사용법:
  scripts/gh-body-patch.py (pr|issue) <번호> <edits.json> [--dry-run]

edits.json:
  [{"old": "바꿀 원문", "new": "새 내용"}, ...]
  old는 그 시점의 본문에 정확히 한 번 나와야 하고, 위에서부터 차례로 적용한다.

올리기 전에 확인하는 것:
  - 바뀐 줄에 이스케이프하지 않은 물결표가 없다(범위는 \\~)
  - 새로 생긴 "Generated with [Claude Code]" 줄이 없다
  - 본문을 받은 뒤 다른 사람이 고치지 않았다
"""
import argparse
import difflib
import json
import os
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from markdown_tilde import unescaped_tilde_lines  # noqa: E402

GENERATED_LINE = "Generated with [Claude Code]"


def fetch_body(kind, number):
    result = subprocess.run(
        ["gh", kind, "view", str(number), "--json", "body"],
        check=True, capture_output=True, text=True,
    )
    return json.loads(result.stdout)["body"].replace("\r\n", "\n")


def apply_edits(body, edits):
    for index, edit in enumerate(edits, start=1):
        old, new = edit["old"], edit["new"]
        count = body.count(old) if old else 0
        if count != 1:
            raise SystemExit(f"edits[{index}]: old가 본문에 {count}번 나온다(정확히 한 번이어야 한다): {old[:60]!r}")
        body = body.replace(old, new)
    return body


def changed_lines(before, after):
    """after에서 새로 생기거나 바뀐 줄 번호(1부터)."""
    matcher = difflib.SequenceMatcher(a=before.split("\n"), b=after.split("\n"), autojunk=False)
    lines = set()
    for tag, _, _, start, end in matcher.get_opcodes():
        if tag in ("replace", "insert"):
            lines.update(range(start + 1, end + 1))
    return lines


def problems(before, after):
    found = []
    after_lines = after.split("\n")
    touched = changed_lines(before, after)
    for number in unescaped_tilde_lines(after):
        if number in touched:
            found.append(f"{number}행에 이스케이프하지 않은 물결표: {after_lines[number - 1].strip()[:100]}")
    if GENERATED_LINE in after and GENERATED_LINE not in before:
        found.append(f'"{GENERATED_LINE}" 줄을 넣지 않는다')
    return found


def main():
    parser = argparse.ArgumentParser(description="PR·이슈 본문의 일부만 바꿔 올린다")
    parser.add_argument("kind", choices=["pr", "issue"])
    parser.add_argument("number", type=int)
    parser.add_argument("edits", help='[{"old": ..., "new": ...}] 형식의 JSON 파일')
    parser.add_argument("--dry-run", action="store_true", help="diff와 검사 결과만 보여 주고 올리지 않는다")
    args = parser.parse_args()

    with open(args.edits, encoding="utf-8") as handle:
        edits = json.load(handle)

    before = fetch_body(args.kind, args.number)
    after = apply_edits(before, edits)
    if after == before:
        print("바뀐 내용이 없다")
        return 0

    sys.stdout.writelines(difflib.unified_diff(
        before.splitlines(keepends=True), after.splitlines(keepends=True),
        fromfile="현재 본문", tofile="새 본문", n=1,
    ))
    print()

    found = problems(before, after)
    if found:
        for item in found:
            print(f"✗ {item}", file=sys.stderr)
        return 1
    if args.dry_run:
        print("dry-run: 올리지 않았다")
        return 0

    if fetch_body(args.kind, args.number) != before:
        print("✗ 본문을 받은 뒤 다른 변경이 있었다. 다시 실행한다", file=sys.stderr)
        return 1
    with tempfile.NamedTemporaryFile("w", suffix=".md", encoding="utf-8", delete=False) as handle:
        handle.write(after)
        path = handle.name
    try:
        subprocess.run(["gh", args.kind, "edit", str(args.number), "--body-file", path],
                       check=True, capture_output=True, text=True)
    finally:
        os.remove(path)

    if fetch_body(args.kind, args.number).rstrip("\n") != after.rstrip("\n"):
        print("✗ 올린 뒤 본문이 의도한 내용과 다르다. 직접 확인한다", file=sys.stderr)
        return 1
    print(f"{args.kind} #{args.number} 본문을 고쳤다")
    return 0


if __name__ == "__main__":
    sys.exit(main())
