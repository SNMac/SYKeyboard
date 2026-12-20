#!/bin/bash
# 키를 길게 누르는 동안 입력창이 textWillChange/textDidChange를 보내는 상황을 만들고, 반복 입력으로 바뀐 글자 수를 센다.
# scripts/sim/session.sh start 뒤에 쓴다.
#
# 사용법: scripts/sim/hold.sh <모드> --key X,Y [--hz 300] [--seconds 3] [--before X,Y] [--field X,Y] [--log <파일>] [--keep]
#   모드      none   콜백을 보내지 않는다(기준값)
#             noop   내용은 그대로 두고 콜백만 초당 --hz번 보낸다
#             head   콜백마다 맨 앞 글자를 바꾼다
#             write  키보드가 글자를 넣거나 지울 때마다 그 쓰기를 콜백으로 감싼다
#   --key     길게 누를 키의 좌표(포인트)
#   --before  길게 누르기 전에 한 번 탭할 좌표. 기호 자판으로 바꿀 때 쓴다
#   --field   입력창을 탭할 좌표. 기본 335,372(iPhone 13 mini에서 글의 끝)
#   --log     누르는 동안 확장이 남긴 로그를 이 파일에 받고, 받은 콜백 수와 미룬 반복 틱 수를 센다
#   --keep    끝난 뒤에도 호스트 앱을 띄워 둔다(화면을 볼 때). 기본은 종료하고 지운다
#
# 호스트 앱(scripts/sim/callback-host/main.swift)을 빌드해 설치하고, 입력창의 글자 수를 누르기 전후로 읽는다.
# 글자 수가 그대로면 실패한다(키보드가 뜨지 않았거나 탭이 빗나간 경우다. 남긴 캡처로 화면을 확인한다).
# 좌표는 iPhone 13 mini의 포인트다. 우리 키보드의 키는 캡처에서 좌표를 구한다.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

BUNDLE_ID=local.sykeyboard.callback-host
MODULE=CallbackHost
LOG_PREDICATE='subsystem BEGINSWITH "github.com-SNMac.SYKeyboard"'

usage() {
    echo "사용법: $0 none|noop|head|write --key X,Y [--hz 300] [--seconds 3] [--before X,Y] [--field X,Y] [--log <파일>] [--keep]" >&2
    exit 2
}

[ $# -ge 1 ] || usage
MODE="$1"; shift
case "$MODE" in none|noop|head|write) ;; *) usage ;; esac
HZ=300; HOLD=3; KEY=""; BEFORE=""; FIELD="335,372"; LOG=""; KEEP=0
while [ $# -gt 0 ]; do
    case "$1" in
        --hz) HZ="${2:-}"; shift 2 || usage ;;
        --seconds) HOLD="${2:-}"; shift 2 || usage ;;
        --key) KEY="${2:-}"; shift 2 || usage ;;
        --before) BEFORE="${2:-}"; shift 2 || usage ;;
        --field) FIELD="${2:-}"; shift 2 || usage ;;
        --log) LOG="${2:-}"; shift 2 || usage ;;
        --keep) KEEP=1; shift ;;
        *) usage ;;
    esac
done
for point in "$KEY" "$FIELD" ${BEFORE:+"$BEFORE"}; do
    case "$point" in [0-9]*,[0-9]*) ;; *) usage ;; esac
done

sim_load_session
command -v idb >/dev/null || sim_die "idb가 필요하다"
APP="$STATE_DIR/$MODULE.app"
SOURCE="$SIM_DIR/callback-host/main.swift"
LOG_PID=""

cleanup() {
    [ -z "$LOG_PID" ] || kill "$LOG_PID" 2>/dev/null
    [ -z "$LOG" ] || rm -f "$LOG.all"
    if [ "$KEEP" = 0 ]; then
        xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
        xcrun simctl uninstall "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
    fi
}
trap cleanup EXIT

# 실패하면 그때의 화면을 남긴다. 호스트 앱은 cleanup이 지운다
fail() {
    local shot="$STATE_DIR/hold-failed.png"
    xcrun simctl io "$UDID" screenshot "$shot" >/dev/null 2>&1 && echo "화면: $shot" >&2
    sim_die "$*"
}

tap() {
    idb ui tap --udid "$UDID" "${1%,*}" "${1#*,}" --duration "${2:-0.1}" >/dev/null 2>&1
}

# 호스트 앱의 라벨 "len=… pushes=… mode=…"
stat_label() {
    idb ui describe-all --udid "$UDID" 2>/dev/null | python3 -c '
import json, sys
try:
    elements = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
for element in elements:
    label = element.get("AXLabel") or ""
    if label.startswith("len="):
        print(label)
        sys.exit(0)
sys.exit(1)'
}

stat_value() {
    printf '%s\n' "$1" | sed -n "s/.*$2=\([0-9][0-9]*\).*/\1/p"
}

if [ ! -x "$APP/$MODULE" ] || [ "$SOURCE" -nt "$APP/$MODULE" ]; then
    rm -rf "$APP"
    mkdir -p "$APP"
    xcrun -sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios16.0-simulator" -module-name "$MODULE" \
        -parse-as-library -O "$SOURCE" -o "$APP/$MODULE" || sim_die "호스트 앱을 빌드하지 못했다"
    cat > "$APP/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleExecutable</key><string>$MODULE</string>
<key>CFBundleName</key><string>$MODULE</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>MinimumOSVersion</key><string>16.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>DTPlatformName</key><string>iphonesimulator</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>$MODULE.SceneDelegate</string>
</dict></array></dict>
</dict>
</dict></plist>
EOF
    codesign -s - --force "$APP" >/dev/null 2>&1 || sim_die "호스트 앱을 서명하지 못했다"
fi
xcrun simctl install "$UDID" "$APP" || sim_die "호스트 앱을 설치하지 못했다"

# log stream은 붙고 나서 몇 초 뒤부터 받으므로 앱을 띄우기 전에 시작한다
if [ -n "$LOG" ]; then
    mkdir -p "$(dirname "$LOG")"
    xcrun simctl spawn "$UDID" log stream --level debug --predicate "$LOG_PREDICATE" > "$LOG.all" 2>&1 &
    LOG_PID=$!
fi

xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
xcrun simctl launch "$UDID" "$BUNDLE_ID" --mode "$MODE" --hz "$HZ" >/dev/null || sim_die "호스트 앱을 띄우지 못했다"
sleep 3
tap "$FIELD"
sleep 2.5
if [ -n "$BEFORE" ]; then
    tap "$BEFORE" 0.05
    sleep 1.2
fi

before_label=$(stat_label) || fail "입력창의 글자 수를 읽지 못했다"
extension=$(sim_extension_pid "$UDID") || fail "우리 키보드가 뜨지 않았다. 입력 앱에서 지구본으로 SY키보드를 고른 뒤 다시 실행한다"
log_start=0
[ -z "$LOG" ] || log_start=$(wc -l < "$LOG.all")

tap "$KEY" "$HOLD"
sleep 1.5

after_label=$(stat_label) || fail "입력창의 글자 수를 읽지 못했다"
before_len=$(stat_value "$before_label" len); after_len=$(stat_value "$after_label" len)
case "$MODE" in
    noop|head) sent="호스트가 보낸 콜백 $(( $(stat_value "$after_label" pushes) - $(stat_value "$before_label" pushes) ))회" ;;
    write) sent="콜백은 키보드의 쓰기마다" ;;
    *) sent="콜백 없음" ;;
esac
echo "$MODE: ${before_len}자 → ${after_len}자 ($((after_len - before_len))), ${HOLD}초, $sent, ${extension#* }"

if [ -n "$LOG" ]; then
    kill "$LOG_PID" 2>/dev/null
    LOG_PID=""
    tail -n +"$((log_start + 1))" "$LOG.all" > "$LOG"
    count() { grep -c -- "$1" "$LOG"; }
    # 문구는 BaseKeyboardViewController와 TextDeletionCoordinator의 로그에서 온다. 그쪽이 바뀌면 여기도 고친다
    echo "확장이 받은 textWillChange $(count '\] textWillChange$')회, textDidChange $(count '\] textDidChange$')회"
    echo "반복 틱: 미룸 $(count '반복 틱을 textDidChange 뒤로 미룸')회, 미룬 틱 실행 $(count '미뤄 둔 반복 틱 실행')회," \
        "폐기 $(count '미뤄 둔 반복 틱 폐기')회, 대기 상한 초과 $(count 'wait limit exceeded')회"
    if [ "$MODE" != none ] && [ "$(count '\] textWillChange$')" = 0 ]; then
        echo "! 콜백을 보냈는데 확장 로그에 textWillChange가 없다. Debug 빌드인지, 로그 문구가 바뀌었는지 확인한다" >&2
    fi
fi

[ "$before_len" != "$after_len" ] || fail "글자 수가 바뀌지 않았다. 키 좌표와 키보드 표시를 확인한다"
