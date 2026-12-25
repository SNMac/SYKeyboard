#!/bin/bash
# 기계적으로 확인할 수 있는 저장소 규칙을 검사한다. 규칙의 이유는 CLAUDE.md에 있다.
#
# 사용법:
#   scripts/check-conventions.sh                staged 변경을 검사한다(.githooks/pre-commit이 이렇게 부른다)
#   scripts/check-conventions.sh --base <rev>   <rev>와 갈라진 뒤의 변경을 작업 트리 기준으로 검사한다
#
# 검사:
#   1. textDocumentProxy는 BaseKeyboardViewController.swift에서 textDocument를 만드는 한 줄에만 나온다
#   2. Logger·OSSignposter의 category에 인스턴스 주소가 없다
#   3. 공유 scheme의 RemotePath가 바뀌지 않았다
#   4. 새로 쓴 마크다운 줄에 이스케이프하지 않은 물결표가 없다
set -u

cd "$(git rev-parse --show-toplevel)" || exit 2

DIFF_TARGET="--cached"
if [ "${1:-}" = "--base" ]; then
    [ -n "${2:-}" ] || { echo "사용법: $0 [--base <rev>]" >&2; exit 2; }
    DIFF_TARGET=$(git merge-base "$2" HEAD) || exit 2
elif [ $# -gt 0 ]; then
    echo "사용법: $0 [--base <rev>]" >&2
    exit 2
fi

failures=0
fail() {
    failures=$((failures + 1))
    printf '✗ %s\n' "$1" >&2
    shift
    [ $# -eq 0 ] || printf '%s\n' "$@" | sed 's/^/    /' >&2
}

# 1. 텍스트 프록시 직접 접근
PROXY_OWNER="Modules/SYKeyboardCore/Presentation/ViewController/Bases/BaseKeyboardViewController.swift"
proxy_hits=$(grep -rn "textDocumentProxy" Modules Keyboards --include='*.swift' | grep -v -E ":[0-9]+:[[:space:]]*//")
proxy_outside=$(printf '%s\n' "$proxy_hits" | grep -v "^$PROXY_OWNER:" | grep -v '^$')
proxy_owner_count=$(printf '%s\n' "$proxy_hits" | grep -c "^$PROXY_OWNER:")
if [ -n "$proxy_outside" ] || [ "$proxy_owner_count" -ne 1 ]; then
    fail "textDocumentProxy는 textDocument(CachingTextDocumentProxy)를 만드는 한 줄에만 쓴다" \
        "직접 읽고 쓰면 콜백 범위 캐시가 비워지지 않는다. textDocument를 거친다." \
        "$(printf '%s\n' "$proxy_hits" | cut -c1-160)"
fi

# 2. Logger category의 인스턴스 주소
category_hits=$(grep -rnE "category:.*(toOpaque|ObjectIdentifier)" Modules Keyboards SYKeyboard --include='*.swift')
if [ -n "$category_hits" ]; then
    fail "Logger·OSSignposter의 category에 인스턴스마다 달라지는 값을 넣지 않는다(#221)" \
        "os_log 객체가 인스턴스마다 생겨 프로세스가 끝날 때까지 남는다. 주소는 로그 메시지에 넣는다." \
        "$(printf '%s\n' "$category_hits" | cut -c1-160)"
fi

# 3. 공유 scheme의 RemotePath
while IFS= read -r scheme; do
    [ -n "$scheme" ] || continue
    if git diff -U0 "$DIFF_TARGET" -- "$scheme" | grep -E '^[+-][^+-]' | grep -q "RemotePath"; then
        fail "$scheme: RemotePath 변경은 커밋하지 않는다" \
            "extension scheme을 빌드하면 Xcode가 이 값을 그 머신의 시뮬레이터 경로로 덮어쓴다." \
            "RemotePath만 바뀌었으면: git restore --staged --worktree -- \"$scheme\""
    fi
done < <(git diff --name-only --diff-filter=ACMR "$DIFF_TARGET" -- 'SYKeyboard.xcodeproj/xcshareddata/xcschemes/*.xcscheme')

# 4. 새로 쓴 마크다운 줄의 물결표
added_lines() {
    git diff -U0 "$DIFF_TARGET" -- "$1" | awk '
        /^@@/ {
            split($3, part, ",")
            start = substr(part[1], 2)
            count = (part[2] == "" ? 1 : part[2])
            if (count > 0) { printf "%s%d-%d", sep, start, start + count - 1; sep = "," }
        }'
}
PYTHON=$(command -v python3)
while IFS= read -r doc; do
    [ -n "$doc" ] || continue
    if [ -z "$PYTHON" ]; then
        echo "python3가 없어 마크다운 물결표 검사를 건너뛴다" >&2
        break
    fi
    lines=$(added_lines "$doc")
    [ -n "$lines" ] || continue
    if [ "$DIFF_TARGET" = "--cached" ]; then
        tilde_hits=$(git show ":$doc" | "$PYTHON" scripts/markdown_tilde.py --label "$doc" --lines "$lines" -)
    else
        tilde_hits=$("$PYTHON" scripts/markdown_tilde.py --label "$doc" --lines "$lines" "$doc")
    fi
    if [ -n "$tilde_hits" ]; then
        fail "$doc: 범위를 나타내는 물결표는 \\~로 쓴다" \
            "~로 감싼 부분이 취소선으로 렌더링된다. 코드 표기는 백틱으로 감싼다." \
            "$tilde_hits"
    fi
done < <(git diff --name-only --diff-filter=ACMR "$DIFF_TARGET" -- '*.md')

if [ "$failures" -gt 0 ]; then
    echo "규칙 검사 실패 ${failures}건. 의도한 변경이면 git commit --no-verify로 건너뛴다." >&2
    exit 1
fi
echo "규칙 검사 통과"
