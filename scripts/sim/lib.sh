#!/bin/bash
# scripts/sim/*.sh가 함께 쓰는 값과 함수. 직접 실행하지 않고 source한다.

SIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 세션 기록은 재부팅 뒤에도 남는 곳에 둔다. 사라지면 stop이 바꾼 값을 되돌릴 수 없다
SIM_STATE_ROOT="${SIM_STATE_ROOT:-$HOME/Library/Caches/sykeyboard-sim}"
SIM_DEVICE_NAME="${SIM_DEVICE_NAME:-iPhone 13 mini}"
SIM_DEVICE_OS="${SIM_DEVICE_OS:-18.6}"
SIM_EXTENSIONS="HangeulEnglishKeyboard HangeulKeyboard EnglishKeyboard"

sim_die() {
    echo "✗ $*" >&2
    exit 1
}

# 기준 기기(이름과 OS가 정확히 일치하는 것)의 UDID
sim_default_udid() {
    xcrun simctl list devices available -j | python3 -c '
import json, sys
name, suffix = sys.argv[1], "iOS-" + sys.argv[2].replace(".", "-")
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if runtime.endswith(suffix):
        for device in devices:
            if device["name"] == name:
                print(device["udid"])
                sys.exit(0)
sys.exit(1)' "$SIM_DEVICE_NAME" "$SIM_DEVICE_OS"
}

# 대상 기기: SIM_UDID > 진행 중인 세션이 하나면 그 기기 > 기준 기기
sim_udid() {
    if [ -n "${SIM_UDID:-}" ]; then
        echo "$SIM_UDID"
        return 0
    fi
    local sessions
    sessions=$(ls "$SIM_STATE_ROOT" 2>/dev/null)
    if [ "$(printf '%s\n' "$sessions" | grep -c .)" -eq 1 ]; then
        echo "$sessions"
        return 0
    fi
    sim_default_udid
}

# Booted, Shutdown 등
sim_device_state() {
    xcrun simctl list devices -j | python3 -c '
import json, sys
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device["udid"] == sys.argv[1]:
            print(device["state"])
            sys.exit(0)
sys.exit(1)' "$1"
}

# session.sh start가 남긴 기록을 읽는다. UDID, HTTP_PORT, IDB_PORT, STATE_DIR 등이 생긴다
sim_load_session() {
    local udid
    udid=$(sim_udid) || sim_die "기기를 찾지 못했다. SIM_UDID로 지정한다"
    STATE_DIR="$SIM_STATE_ROOT/$udid"
    [ -f "$STATE_DIR/session.env" ] || sim_die "시작한 세션이 없다. 먼저 scripts/sim/session.sh start"
    # shellcheck disable=SC1091
    source "$STATE_DIR/session.env"
}

# 그 기기에서 떠 있는 키보드 확장의 "pid 이름". 다른 기기의 같은 확장과 섞이지 않게 실행 경로의 UDID로 고른다
sim_extension_pid() {
    local udid="$1" names="${2:-$SIM_EXTENSIONS}" name pid
    for name in $names; do
        pid=$(ps -eo pid=,command= | grep "/$udid/" | grep "/$name.appex/$name" | grep -v grep | awk '{print $1}' | head -1)
        if [ -n "$pid" ]; then
            echo "$pid $name"
            return 0
        fi
    done
    return 1
}
