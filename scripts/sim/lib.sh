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

# 그 기기에서 실행 중인 키보드 확장의 "pid 이름"을 한 줄씩. 화면에 떠 있는지는 보지 않는다(sim_require_keyboard가 본다).
# 실행 경로나 부모 프로세스로 찾지 않고 기기에 묻는다. 복제한 기기의 확장은 원본 기기 경로의 실행 파일로 뜨고,
# lldb를 붙이면 부모 프로세스가 바뀐다
sim_extension_pids() {
    xcrun simctl spawn "$1" launchctl list 2>/dev/null | awk -v names="${2:-$SIM_EXTENSIONS}" '
        BEGIN { count = split(names, name, " ") }
        $1 ~ /^[0-9]+$/ {
            for (i = 1; i <= count; i++)
                if ($3 ~ ("SYKeyboard\\." name[i] "([^A-Za-z]|$)")) { print $1, name[i]; found = 1 }
        }
        END { exit !found }'
}

# 확장 <pid>의 키보드가 <시작 시각>(epoch 초)부터 화면에 나타난 횟수와, 지금 떠 있으면 1 아니면 0을 "횟수 상태"로 출력한다.
# BaseKeyboardViewController가 나타나고 사라질 때 KeyboardDiagnostics로 남기는 문구를 센다(그쪽이 바뀌면 여기도 고친다).
# 확장이 실행 중인지나 VC가 만들어졌는지로는 알 수 없다. 비밀번호 입력창에서는 VC를 만들었다가 바로 끊고, 확장이 느리면 VC가
# 연결된 채로 시스템 키보드가 뜬다. Crashlytics가 파일당 64KB만 남기므로 한 번에 100회 넘게 띄우면 적게 셀 수 있다
sim_keyboard_shows() {
    local root
    root=$(lsof -p "$1" -Fn 2>/dev/null | sed -n 's|^n\(.*/com\.crashlytics\.data/[^/]*/v5\)/reports/.*|\1|p' | head -1)
    [ -n "$root" ] || return 1
    python3 - "$root" "$2" <<'PYTHON'
import glob, json, sys
events = []
for path in glob.glob(sys.argv[1] + "/reports/*/*/log_*.clsrecord"):
    for line in open(path, errors="replace"):
        try:
            entry = json.loads(line)["log"]
            message = bytes.fromhex(entry["msg"]).decode(errors="replace")
        except (ValueError, KeyError, TypeError):
            continue
        if entry["time"] / 1000 >= float(sys.argv[2]) and message.startswith(("keyboard appeared", "keyboard will disappear")):
            events.append((entry["time"], message.startswith("keyboard appeared")))
events.sort()
print(sum(up for _, up in events), int(bool(events) and events[-1][1]))
PYTHON
}

# 확장 <pid>가 <시작 시각>(epoch 초)부터 만든 키보드 VC 중 호스트에 연결된 것이 남아 있는지 UIKit의 ViewServices 로그로 본다.
# 호스트 앱이 표시 중에 죽으면 확장에는 사라짐 콜백이 오지 않아 sim_keyboard_shows만으로는 떠 있는 것처럼 보인다
sim_keyboard_connected() {
    xcrun simctl spawn "$1" log show --start "$(date -r "$3" "+%F %T")" --style compact \
        --predicate "processIdentifier == $2 AND subsystem == \"com.apple.UIKit\" AND category == \"ViewServices\"" 2>/dev/null | awk '
        match($0, /Operator: 0x[0-9a-f]+/) {
            operator = substr($0, RSTART, RLENGTH)
            if (/Received request to create view controller/) connected[operator] = 1
            else if (/for disconnection/) delete connected[operator]
        }
        END { for (operator in connected) exit 0; exit 1 }'
}

# SY키보드가 지금 화면에 떠 있고 멈춰 있지 않으면 "pid 이름"을 출력하고, 아니면 이유를 말하고 실패한다.
# 측정하거나 lldb를 붙이기 전에 부른다. $(…) 안에서 부르므로 호출한 쪽이 || exit 1 한다
sim_require_keyboard() {
    local found pid name started shows
    local reason="실행 중인 키보드 확장이 없다. 입력 앱에서 지구본으로 SY키보드를 고른다"
    found=$(sim_extension_pids "$1" "${2:-$SIM_EXTENSIONS}")
    while read -r pid name; do
        [ -n "$pid" ] || continue
        case "$(ps -p "$pid" -o stat=)" in
            *X*) ;; # lldb가 붙어 추적하는 중이다. 중단점에서 잠깐 멈춘 것은 정상이다
            T*)
                reason="$name(pid $pid)이 멈춰 있다. lldb를 detach하지 않고 끝내면 이렇게 남는다. kill -9 $pid 뒤 키보드를 다시 띄운다"
                continue ;;
        esac
        started=$(LC_ALL=C date -j -f "%a %b %d %T %Y" "$(LC_ALL=C ps -p "$pid" -o lstart= | sed 's/ *$//')" +%s 2>/dev/null)
        shows=$(sim_keyboard_shows "$pid" "${started:-0}") || {
            reason="$name(pid $pid)의 진단 로그를 찾지 못해 화면에 떴는지 알 수 없다"
            continue
        }
        if [ "${shows#* }" = 1 ] && sim_keyboard_connected "$1" "$pid" "${started:-0}"; then
            echo "$pid $name"
            return 0
        fi
        reason="$name(pid $pid)은 실행 중이지만 화면에 떠 있지 않다. 키보드가 내려갔거나, 비밀번호 입력창이거나, 다른 키보드가 골라져 있다. 골라져 있는데도 시스템 키보드가 뜨면 kill -9 $pid 뒤 다시 띄운다"
    done <<< "$found"
    sim_die "$reason"
}

# 그 기기에서 <시작 시각>(YYYY-MM-DD HH:MM:SS)부터 난 크래시 리포트를 "installed|system<탭>프로세스<탭>경로"로 한 줄씩.
# installed는 기기에 설치한 앱과 확장이다. macOS가 시뮬레이터의 리포트도 Mac의 폴더에 쓰므로 coalition의 UDID로 기기를 가린다
sim_crash_reports() {
    python3 - "$1" "$2" <<'PYTHON'
import glob, json, os, sys
from datetime import datetime
udid, since = sys.argv[1], datetime.strptime(sys.argv[2], "%Y-%m-%d %H:%M:%S").timestamp()
root = os.path.expanduser("~/Library/Logs/DiagnosticReports")
for path in sorted(glob.glob(root + "/*.ips") + glob.glob(root + "/Retired/*.ips"), key=os.path.getmtime):
    if os.path.getmtime(path) < since:
        continue
    try:
        report = json.loads(open(path, errors="replace").read().split("\n", 1)[1])
    except (ValueError, IndexError):
        continue
    process_path = report.get("procPath") or ""
    if udid in (report.get("coalitionName") or process_path):
        kind = "installed" if "/data/Containers/" in process_path else "system"
        print(kind, report.get("procName") or "?", path, sep="\t")
PYTHON
}
