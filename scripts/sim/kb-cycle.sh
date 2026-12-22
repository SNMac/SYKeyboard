#!/bin/bash
# 키보드를 띄웠다 내리기를 반복한다. scripts/sim/session.sh start 뒤에 쓴다.
#
# 사용법: scripts/sim/kb-cycle.sh <횟수> [--show-ms 400] [--gap 2] [--keep-up]
#   --show-ms  키보드를 띄워 두는 시간(ms)
#   --gap      내린 뒤 다음 탭까지 기다리는 시간(초). 끊긴 VC의 해제가 시작되기까지 1초쯤 걸린다
#   --keep-up  마지막에 한 번 더 띄운 채로 끝낸다. lldb는 키보드가 떠 있어야 붙는다
#
# Safari의 테스트 페이지를 탭 한 번에 한 사이클씩 돌린다. 페이지가 남긴 기록으로 실제 표시·숨김 횟수를 세고,
# 요청한 횟수와 다르면 실패한다(알림이 화면을 가렸거나 탭이 빗나간 경우다. 캡처로 화면을 확인한다).
# 페이지는 어느 키보드가 떴는지 모르므로 SY키보드가 다 나타난 횟수도 세고, 표시 횟수보다 적으면 실패한다.
# 탭 좌표는 iPhone 13 mini의 포인트다. 다른 기기는 SIM_TAP_X, SIM_TAP_Y로 바꾼다.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
    echo "사용법: $0 <횟수> [--show-ms 400] [--gap 2] [--keep-up]" >&2
    exit 2
}

[ $# -ge 1 ] || usage
COUNT="$1"; shift
SHOW_MS=400; GAP=2; KEEP=0
while [ $# -gt 0 ]; do
    case "$1" in
        --show-ms) SHOW_MS="${2:-}"; shift 2 || usage ;;
        --gap) GAP="${2:-}"; shift 2 || usage ;;
        --keep-up) KEEP=1; shift ;;
        *) usage ;;
    esac
done
case "$COUNT" in ''|*[!0-9]*) usage ;; esac

sim_load_session
command -v idb >/dev/null || sim_die "idb가 필요하다"
TAP_X="${SIM_TAP_X:-187}"; TAP_Y="${SIM_TAP_Y:-300}"
RUN="r$(date +%H%M%S)$$"
XS=$(python3 -c 'import sys
count, show, keep = int(sys.argv[1]), sys.argv[2], sys.argv[3] == "1"
print(",".join([show] * count + (["-1"] if keep else [])))' "$COUNT" "$SHOW_MS" "$KEEP")
WAIT=$(python3 -c 'import sys; print(int(sys.argv[1]) / 1000 + float(sys.argv[2]))' "$SHOW_MS" "$GAP")

tap() {
    idb ui tap --udid "$UDID" "$TAP_X" "$TAP_Y" >/dev/null 2>&1
}

# 확장이 꺼져 있었으면 첫 표시는 프로세스가 뜨는 동안 끝나 나타남으로 세어지지 않을 수 있다. 그 1회는 봐준다
COLD=1; sim_extension_pids "$UDID" >/dev/null && COLD=0
STARTED=$(date +%s)
xcrun simctl openurl "$UDID" "http://127.0.0.1:$HTTP_PORT/kb-cycle.html?run=$RUN&xs=$XS"
sleep 4
for ((i = 0; i < COUNT; i++)); do
    tap
    sleep "$WAIT"
done
if [ "$KEEP" = 1 ]; then
    tap
    sleep 3
fi

shown=$(grep "run=$RUN&" "$STATE_DIR/http.log" | grep -c "ev=focus")
hidden=$(grep "run=$RUN&" "$STATE_DIR/http.log" | grep -c "ev=blur")
ours=0
while read -r pid _; do
    [ -n "$pid" ] && shows=$(sim_keyboard_shows "$pid" "$STARTED") && ours=$((ours + ${shows% *}))
done <<< "$(sim_extension_pids "$UDID")"
echo "표시 ${shown}회, 숨김 ${hidden}회 (요청: 표시 $((COUNT + KEEP))회, 숨김 ${COUNT}회), SY키보드 ${ours}회"
[ "$shown" -eq $((COUNT + KEEP)) ] && [ "$hidden" -eq "$COUNT" ] || exit 1
[ "$ours" -ge $((shown > 1 ? shown - COLD : shown)) ] || sim_die "표시 ${shown}회 중 SY키보드가 뜬 것은 ${ours}회다. 나머지는 다른 키보드가 떴거나 다 나타나기 전에 내려갔다. 화면을 캡처해 보고, SY키보드면 --show-ms를 늘린다"
[ "$KEEP" = 0 ] || sim_require_keyboard "$UDID" >/dev/null || exit 1
