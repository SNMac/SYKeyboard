#!/bin/bash
# 시뮬레이터 기기의 크래시 리포트와 로그를 거르지 않고 한 폴더에 저장한다. 기기를 지우거나 앱을 다시 설치하면 사라지는 것들이다.
#
# 사용법: scripts/sim/evidence.sh <저장할 폴더> [--since "YYYY-MM-DD HH:MM:SS"]
#   --since  이때부터의 기록을 저장한다. 기본은 1시간 전
#
# 저장하는 것:
#   crashes/           이 기기에서 난 크래시 리포트(.ips)
#   system.logarchive  모든 프로세스의 로그. 거르는 것은 읽을 때 한다: log show <폴더>/system.logarchive --predicate '…'
#   diagnostics.txt    확장이 Crashlytics에 남긴 진단 로그(KeyboardDiagnostics.log)를 시각순으로 푼 것
#   info.txt           기기, OS, 앱 버전, 저장소 커밋, 기간
#
# 기기가 켜져 있어야 한다. .debug 로그는 시스템이 저장하지 않으므로 여기에도 없다(log stream으로 미리 받는다).
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
    echo "사용법: $0 <저장할 폴더> [--since \"YYYY-MM-DD HH:MM:SS\"]" >&2
    exit 2
}

[ $# -ge 1 ] || usage
OUT="$1"; shift
SINCE=$(date -v-1H "+%F %T")
while [ $# -gt 0 ]; do
    case "$1" in
        --since) SINCE="${2:-}"; shift 2 || usage ;;
        *) usage ;;
    esac
done
date -j -f "%F %T" "$SINCE" >/dev/null 2>&1 || usage
UDID=$(sim_udid) || sim_die "기기를 찾지 못했다. SIM_UDID로 지정한다"
[ "$(sim_device_state "$UDID")" = "Booted" ] || sim_die "기기가 꺼져 있다: $UDID"
[ ! -e "$OUT" ] || sim_die "이미 있는 폴더다: $OUT"
mkdir -p "$OUT/crashes"
OUT="$(cd "$OUT" && pwd)"

sim_crash_reports "$UDID" "$SINCE" | while IFS=$'\t' read -r kind name path; do
    cp "$path" "$OUT/crashes/" && echo "크래시: $name ($kind) $(basename "$path")"
done

xcrun simctl spawn "$UDID" log collect --start "$SINCE" --output "$OUT/system.logarchive" > "$OUT/log-collect.txt" 2>&1
[ -d "$OUT/system.logarchive" ] || { cat "$OUT/log-collect.txt" >&2; sim_die "로그를 저장하지 못했다"; }
rm -f "$OUT/log-collect.txt"

python3 - "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data" "$SINCE" > "$OUT/diagnostics.txt" <<'PYTHON'
import glob, json, sys
from datetime import datetime
data, since = sys.argv[1], datetime.strptime(sys.argv[2], "%Y-%m-%d %H:%M:%S").timestamp()
rows = []
for path in glob.glob(data + "/Containers/Data/PluginKitPlugin/*/Library/Caches/com.crashlytics.data/*/v5/reports/*/*/log_*.clsrecord"):
    bundle, session = path.split("/com.crashlytics.data/")[1].split("/")[0], path.split("/")[-2][:8]
    for line in open(path, errors="replace"):
        try:
            entry = json.loads(line)["log"]
            row = (entry["time"] / 1000, bundle.split(".")[-1], session, bytes.fromhex(entry["msg"]).decode(errors="replace"))
        except (ValueError, KeyError, TypeError):
            continue
        if row[0] >= since:
            rows.append(row)
for at, name, session, message in sorted(rows):
    print(datetime.fromtimestamp(at).isoformat(" ", "milliseconds"), name, session, message)
PYTHON

{
    echo "기기: $(xcrun simctl list devices | grep "$UDID" | sed 's/^ *//')"
    echo "OS: $(xcrun simctl getenv "$UDID" SIMULATOR_RUNTIME_VERSION)"
    APP=$(xcrun simctl get_app_container "$UDID" github.com-SNMac.SYKeyboard app 2>/dev/null)
    echo "앱: $(plutil -extract CFBundleShortVersionString raw "$APP/Info.plist" 2>/dev/null) ($(plutil -extract CFBundleVersion raw "$APP/Info.plist" 2>/dev/null))"
    echo "저장소: $(git -C "$SIM_DIR" rev-parse --short HEAD 2>/dev/null) (설치된 앱의 커밋과 다를 수 있다)"
    echo "기간: $SINCE ~ $(date "+%F %T")"
} > "$OUT/info.txt"

echo "저장: $OUT (크래시 $(ls "$OUT/crashes" | grep -c .)건, 진단 로그 $(grep -c . "$OUT/diagnostics.txt")줄, $(du -sh "$OUT" | cut -f1 | tr -d ' '))"
