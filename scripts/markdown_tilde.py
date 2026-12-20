#!/usr/bin/env python3
"""마크다운에서 이스케이프하지 않은 물결표(~)를 찾는다.

GitHub 등 여러 렌더러가 `~`로 감싼 부분을 취소선으로 바꾸므로 범위는 `\\~`로 쓴다(CLAUDE.md `문서 작성 규칙`).
코드 블록 안, 백틱 안, `\\~`는 그대로 둔다.

사용법:
  markdown_tilde.py <파일>                      파일 전체를 검사한다
  markdown_tilde.py --lines 3,7-9 <파일>        그 줄만 검사한다
  ... | markdown_tilde.py --label <이름> -      표준 입력을 검사한다(출력의 파일 이름은 <이름>)
"""
import argparse
import re
import sys

FENCE = re.compile(r"^\s*(`{3,}|~{3,})")
INLINE_CODE = re.compile(r"(`+)(?:(?!\1).)*\1")


def unescaped_tilde_lines(text):
    """이스케이프하지 않은 물결표가 있는 줄 번호(1부터)를 돌려준다."""
    found = []
    fence = None
    for number, line in enumerate(text.split("\n"), start=1):
        marker = FENCE.match(line)
        if marker:
            kind = marker.group(1)[0]
            if fence is None:
                fence = kind
            elif fence == kind:
                fence = None
            continue
        if fence is not None:
            continue
        rest = INLINE_CODE.sub("", line).replace("\\~", "")
        if "~" in rest:
            found.append(number)
    return found


def parse_lines(spec):
    wanted = set()
    for part in filter(None, spec.split(",")):
        first, _, last = part.partition("-")
        wanted.update(range(int(first), int(last or first) + 1))
    return wanted


def main():
    parser = argparse.ArgumentParser(description="마크다운의 이스케이프하지 않은 물결표를 찾는다")
    parser.add_argument("path", help="검사할 파일. '-'는 표준 입력")
    parser.add_argument("--lines", help="검사할 줄. 예: 3,7-9")
    parser.add_argument("--label", help="출력에 쓸 파일 이름")
    args = parser.parse_args()

    if args.path == "-":
        text = sys.stdin.read()
    else:
        with open(args.path, encoding="utf-8") as handle:
            text = handle.read()
    wanted = parse_lines(args.lines) if args.lines is not None else None
    lines = text.split("\n")
    hits = [n for n in unescaped_tilde_lines(text) if wanted is None or n in wanted]
    for number in hits:
        print(f"{args.label or args.path}:{number}: {lines[number - 1].strip()[:120]}")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
