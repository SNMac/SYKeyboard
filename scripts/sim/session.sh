#!/bin/bash
# 시뮬레이터에서 실제 키보드를 띄워 확인하기 위한 준비와 정리.
#
# 사용법:
#   scripts/sim/session.sh start    기기를 켜고, 소프트웨어 키보드가 보이게 하고, 테스트 페이지 서버와 idb 연결을 띄운다
#   scripts/sim/session.sh stop     start가 바꾼 것만 되돌린다(설정 값 복원, 띄운 프로세스 종료, 직접 켠 기기 종료).
#                                   그사이 앱이나 확장이 죽었으면 먼저 evidence.sh로 증거를 저장한다
#   scripts/sim/session.sh status
#
# 환경 변수: SIM_UDID(기본: iPhone 13 mini / iOS 18.6), SIM_HTTP_PORT(8765), SIM_IDB_PORT(10921)
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# true면 시뮬레이터가 소프트웨어 키보드를 숨긴다. 숨겨진 동안에는 키보드 VC가 만들어지기만 하고 나타나지 않는다
DOMAIN=com.apple.keyboard.preferences
KEY=AutomaticMinimizationEnabled

port_free() {
    ! lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
}

# pid가 그사이 다른 프로그램에 다시 쓰였을 수 있으므로 명령 이름을 확인하고 멈춘다
stop_process() {
    local pid="$1" expected="$2"
    [ -n "$pid" ] || return 0
    if ps -p "$pid" -o command= 2>/dev/null | grep -q "$expected"; then
        kill "$pid" 2>/dev/null
    fi
}

start() {
    local udid state_dir state_file http_port idb_port booted_by_us=0 original
    udid=$(sim_udid) || sim_die "기기를 찾지 못했다: $SIM_DEVICE_NAME / iOS $SIM_DEVICE_OS. SIM_UDID로 지정한다"
    state_dir="$SIM_STATE_ROOT/$udid"
    state_file="$state_dir/session.env"
    [ ! -f "$state_file" ] || sim_die "이미 시작한 세션이 있다. 먼저 stop한다: $state_file"
    http_port="${SIM_HTTP_PORT:-8765}"
    idb_port="${SIM_IDB_PORT:-10921}"
    port_free "$http_port" || sim_die "포트 $http_port 를 다른 프로그램이 쓰고 있다. SIM_HTTP_PORT로 바꾼다"
    port_free "$idb_port" || sim_die "포트 $idb_port 를 다른 프로그램이 쓰고 있다. SIM_IDB_PORT로 바꾼다"

    if [ "$(sim_device_state "$udid")" != "Booted" ]; then
        xcrun simctl bootstatus "$udid" -b >/dev/null || sim_die "기기를 켜지 못했다: $udid"
        booted_by_us=1
    fi
    original=$(xcrun simctl spawn "$udid" defaults read "$DOMAIN" "$KEY" 2>/dev/null) || original=unset

    # 바꾸기 전에 되돌릴 값을 먼저 적어 둔다. 중간에 실패해도 stop이 되돌릴 수 있다
    mkdir -p "$state_dir"
    {
        echo "UDID=$udid"
        echo "HTTP_PORT=$http_port"
        echo "IDB_PORT=$idb_port"
        echo "BOOTED_BY_US=$booted_by_us"
        echo "ORIGINAL_MINIMIZATION=$original"
        echo "STARTED_AT='$(date "+%F %T")'"
    } > "$state_file"

    xcrun simctl spawn "$udid" defaults write "$DOMAIN" "$KEY" -bool false

    nohup python3 -m http.server "$http_port" --bind 127.0.0.1 --directory "$SIM_DIR/web" > "$state_dir/http.log" 2>&1 &
    echo "HTTP_PID=$!" >> "$state_file"

    if command -v idb >/dev/null && command -v idb_companion >/dev/null; then
        nohup idb_companion --udid "$udid" --grpc-port "$idb_port" > "$state_dir/idb.log" 2>&1 &
        echo "IDB_PID=$!" >> "$state_file"
        for _ in $(seq 1 30); do
            port_free "$idb_port" || break
            sleep 0.5
        done
        idb connect localhost "$idb_port" >/dev/null 2>&1 || echo "idb connect 실패: $state_dir/idb.log 를 본다" >&2
    else
        echo "idb가 없어 탭 자동화(kb-cycle.sh)는 쓸 수 없다" >&2
    fi

    echo "시작: $udid (http://127.0.0.1:$http_port/, 기록 $state_dir)"
    echo "키보드가 보이지 않으면 입력 앱을 다시 띄운다. 끝나면 scripts/sim/session.sh stop"
}

stop() {
    local restarted=0 save_failed=0 evidence
    sim_load_session
    stop_process "${HTTP_PID:-}" "http.server"
    if [ -n "${IDB_PID:-}" ]; then
        idb disconnect localhost "$IDB_PORT" >/dev/null 2>&1
        stop_process "$IDB_PID" "idb_companion"
    fi

    if [ "$(sim_device_state "$UDID")" != "Booted" ]; then
        xcrun simctl bootstatus "$UDID" -b >/dev/null || sim_die "값을 되돌리려면 기기를 켜야 하는데 켜지 못했다: $UDID"
        restarted=1
    fi
    case "$ORIGINAL_MINIMIZATION" in
        1) xcrun simctl spawn "$UDID" defaults write "$DOMAIN" "$KEY" -bool true ;;
        0) xcrun simctl spawn "$UDID" defaults write "$DOMAIN" "$KEY" -bool false ;;
        *) xcrun simctl spawn "$UDID" defaults delete "$DOMAIN" "$KEY" 2>/dev/null ;;
    esac
    echo "$KEY = $(xcrun simctl spawn "$UDID" defaults read "$DOMAIN" "$KEY" 2>/dev/null || echo "(없음)") (원래 값 $ORIGINAL_MINIMIZATION)"

    # 설치한 앱이나 확장이 죽었으면 기기를 끄거나 지우기 전에 증거를 저장한다
    if [ -n "${STARTED_AT:-}" ] && sim_crash_reports "$UDID" "$STARTED_AT" | grep -q "^installed"; then
        evidence="$HOME/Library/Logs/sykeyboard-sim/$(date +%F-%H%M%S)"
        echo "이 세션에서 앱이나 확장이 죽었다. 증거를 저장한다"
        SIM_UDID="$UDID" "$SIM_DIR/evidence.sh" "$evidence" --since "$STARTED_AT" || save_failed=1
    fi

    if [ "$BOOTED_BY_US" = 1 ] || [ "$restarted" = 1 ]; then
        xcrun simctl shutdown "$UDID"
    fi
    rm -rf "$STATE_DIR"
    echo "정리: $UDID ($(sim_device_state "$UDID"))"
    [ "$save_failed" = 0 ] || sim_die "증거를 저장하지 못했다. 기기를 지우기 전에 scripts/sim/evidence.sh로 다시 저장한다"
}

status() {
    sim_load_session
    cat "$STATE_DIR/session.env"
    echo "기기: $(sim_device_state "$UDID")"
    echo "$KEY: $(xcrun simctl spawn "$UDID" defaults read "$DOMAIN" "$KEY" 2>/dev/null || echo "(없음)")"
    ps -p "${HTTP_PID:-0}" -o command= 2>/dev/null | grep -q "http.server" && echo "테스트 페이지 서버: 실행 중" || echo "테스트 페이지 서버: 없음"
    ps -p "${IDB_PID:-0}" -o command= 2>/dev/null | grep -q "idb_companion" && echo "idb companion: 실행 중" || echo "idb companion: 없음"
    sim_extension_pids "$UDID" | sed 's/^/실행 중인 키보드 확장(pid 이름): /'
    echo "화면에 떠 있는 SY키보드: $(sim_require_keyboard "$UDID" 2>&1)"
}

case "${1:-}" in
    start) start ;;
    stop) stop ;;
    status) status ;;
    *) echo "사용법: $0 start|stop|status" >&2; exit 2 ;;
esac
