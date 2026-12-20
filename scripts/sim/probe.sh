#!/bin/bash
# 떠 있는 키보드 확장에 lldb를 붙여 scripts/sim/heapsnap.py·resprobe.py의 명령을 차례로 실행한다.
#
# 사용법: scripts/sim/probe.sh [-e 확장 이름] "<명령>" ["<명령>" …]
#   예: scripts/sim/probe.sh "heapdump out/a.tsv" "sidetables"
#       scripts/sim/probe.sh "viewchain SYKeyboardCore.SpaceButton 3"
#
# 명령은 두 파일의 머리말에 있다. 명령 안의 상대 경로는 지금 폴더 기준이다.
# 키보드가 화면에 떠 있어야 한다(scripts/sim/kb-cycle.sh --keep-up 뒤에 부른다).
# lldb가 내는 그 밖의 줄까지 보려면 SIM_PROBE_VERBOSE=1을 준다.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

EXTENSION=""
if [ "${1:-}" = "-e" ]; then
    EXTENSION="${2:-}"
    shift 2 || true
fi
[ $# -ge 1 ] || { echo "사용법: $0 [-e 확장 이름] \"<명령>\" [\"<명령>\" …]" >&2; exit 2; }

UDID=$(sim_udid) || sim_die "기기를 찾지 못했다. SIM_UDID로 지정한다"
FOUND=$(sim_extension_pid "$UDID" "$EXTENSION") || sim_die "기기 $UDID 에 떠 있는 키보드 확장이 없다"
PID=${FOUND%% *}

ARGS=(--batch -p "$PID"
    -o "command script import \"$SIM_DIR/heapsnap.py\""
    -o "command script import \"$SIM_DIR/resprobe.py\"")
for command in "$@"; do
    ARGS+=(-o "$command")
done
ARGS+=(-o "detach")

echo "${FOUND#* } pid $PID"
if [ "${SIM_PROBE_VERBOSE:-0}" = 1 ]; then
    xcrun lldb "${ARGS[@]}" 2>&1
else
    xcrun lldb "${ARGS[@]}" 2>&1 \
        | grep -E "^(heapsnap|heapaddrs|heapdump|objdesc|viewchain|oslogcats|sidetables|tracerun)|^0x[0-9a-f]+ window=|error:|찾지 못함"
fi
