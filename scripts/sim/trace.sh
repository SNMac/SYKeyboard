#!/bin/bash
# 키보드를 띄웠다 내리는 동안 확장 프로세스에서 불린 함수와 호출 스택을 기록한다.
#
# 사용법: scripts/sim/trace.sh <횟수> <out.txt> ['<패턴>' …]
#   패턴: os_log_create 또는 함수 이름 정규식. 생략하면 resprobe.py의 기본 목록을 쓴다
#   예: scripts/sim/trace.sh 3 out/trace.txt '^-\[NSXPCConnection (init|dealloc)'
# UIKit 메서드에 걸면 확장 안에 있는 UIKit 내부 VC의 호출도 함께 잡힌다. 누구의 호출인지는 줄마다 적히는 self의 클래스와
# 끝에 나오는 클래스별 횟수로 가린다(viewWillDisappear:에는 우리 VC와 _UIViewServiceViewControllerOperator가 같이 걸린다).
#
# 키보드를 띄워 두고 lldb를 붙여 tracerun을 시작한 뒤, 표시·숨김을 <횟수>번 하고 키보드를 띄운 채로 끝낸다.
# scripts/sim/session.sh start 뒤에 쓴다. 패턴과 파일 경로에는 작은따옴표를 넣지 않는다.
# 중단점에 걸릴 때마다 프로세스가 잠깐 멈추므로 자주 불리는 함수를 걸면 키보드가 느려진다.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -ge 2 ] || { echo "사용법: $0 <횟수> <out.txt> ['<패턴>' …]" >&2; exit 2; }
COUNT="$1"
mkdir -p "$(dirname "$2")"
OUT="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
shift 2
case "$COUNT" in ''|*[!0-9]*) echo "횟수는 숫자여야 한다" >&2; exit 2 ;; esac

PATTERNS=""
for pattern in "$@"; do
    PATTERNS="$PATTERNS '$pattern'"
done
# 반복이 끝나면 아래에서 .stop 파일로 끝내므로, 여기 시간은 반복이 멈췄을 때의 상한이다
LIMIT=$((COUNT * 5 + 40))

"$SIM_DIR/kb-cycle.sh" 0 --keep-up >/dev/null || sim_die "키보드를 띄우지 못했다"
rm -f "$OUT" "$OUT.stop"
"$SIM_DIR/probe.sh" "tracerun $LIMIT '$OUT'$PATTERNS" > "$OUT.lldb.log" 2>&1 &
PROBE=$!
for _ in $(seq 1 120); do
    grep -q "READY" "$OUT" 2>/dev/null && break
    sleep 1
done
if ! grep -q "READY" "$OUT" 2>/dev/null; then
    kill "$PROBE" 2>/dev/null
    cat "$OUT.lldb.log" >&2
    sim_die "중단점을 걸지 못했다"
fi

# 중단점이 확장을 늦추므로, 다 나타나기 전에 내려가거나 다 내려가기 전에 다음 탭이 들어가지 않게 여유를 둔다
"$SIM_DIR/kb-cycle.sh" "$COUNT" --show-ms 1500 --gap 3 --keep-up
CYCLE=$?
sleep 1
touch "$OUT.stop"
wait "$PROBE"
grep -E "^tracerun|error:" "$OUT.lldb.log"
rm -f "$OUT.lldb.log" "$OUT.stop"
echo "기록 $(grep -c . "$OUT")줄: $OUT"
exit "$CYCLE"
