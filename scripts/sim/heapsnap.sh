#!/bin/bash
# 떠 있는 키보드 확장의 힙을 클래스별로 세어 JSON으로 저장한다.
#
# 사용법: scripts/sim/heapsnap.sh <out.json> [확장 이름]
#   확장 이름: HangeulEnglishKeyboard, HangeulKeyboard, EnglishKeyboard. 생략하면 떠 있는 것을 찾는다
#
# 키보드가 화면에 떠 있어야 한다. 숨겨지면 프로세스가 일시 중단되어 표현식이 돌지 않는다
# (scripts/sim/kb-cycle.sh --keep-up 뒤에 부른다). 여러 번 찍은 결과는 scripts/sim/heapdiff.py로 비교한다.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -ge 1 ] || { echo "사용법: $0 <out.json> [확장 이름]" >&2; exit 2; }
mkdir -p "$(dirname "$1")"
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
UDID=$(sim_udid) || sim_die "기기를 찾지 못했다. SIM_UDID로 지정한다"
FOUND=$(sim_extension_pid "$UDID" "${2:-}") || sim_die "기기 $UDID 에 떠 있는 키보드 확장이 없다"
PID=${FOUND%% *}

rm -f "$OUT"
xcrun lldb --batch -p "$PID" \
    -o "command script import \"$SIM_DIR/heapsnap.py\"" \
    -o "heapsnap $OUT" \
    -o "detach" 2>&1 | grep -E "heapsnap:|error:" | cut -c1-200
[ -s "$OUT" ] || sim_die "결과를 만들지 못했다(${FOUND#* } pid $PID). 키보드가 떠 있는지 확인한다"
echo "${FOUND#* } pid $PID"
