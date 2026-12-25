#!/usr/bin/env python3
"""고른 테스트 묶음을 실행하고 결과만 짧게 보여 준다.

xcodebuild의 로그 형식은 병렬 실행 여부에 따라 다르고 다른 로그와 섞이므로, 결과 묶음(.xcresult)에서 센다.
묶음 이름이 틀렸거나 함수 단위로 좁혀서 0개가 실행되면 xcodebuild는 성공이라고 하지만 이 도구는 실패로 끝난다.

사용법:
  scripts/run-tests.py [묶음 타입 이름 ...] [--patch <파일|->] [--clone] [--timeout 초] [-- xcodebuild 추가 인자]

  scripts/run-tests.py NaratgeulProcessorTests HangeulAutomataTests
  scripts/run-tests.py KeyboardDiagnosticsTests/RepeatTickDeferralTests      # 중첩 묶음
  scripts/run-tests.py                                                       # 전체
  scripts/run-tests.py --clone TextDeletionCoordinatorTests -- -parallel-testing-enabled NO

--patch: 패치를 작업 폴더에 넣고 실행한 뒤 되돌린다. 수정 전 코드에서 테스트가 실패하는지 볼 때 쓴다.
  git diff 형식이다. 손으로 쓸 때는 @@ -1 +1 @@처럼 번호가 틀려도 되지만, 그때는 문맥이 파일의 한 곳과만 맞아야 한다.
  -는 표준 입력이다.
  커밋하지 않은 변경은 그대로 둔 채 그 위에 넣고, 되돌릴 때는 넣기 직전 내용으로 돌린다.
  실행이 강제로 끊겨 되돌리지 못했으면 다음 실행이 먼저 되돌린다.
--clone: 대상 기기를 복제해 그 기기에서 실행하고 지운다. 대상 기기가 꺼져 있어야 한다.

기기는 scripts/sim/과 같이 고른다. 기본은 iPhone 13 mini / iOS 18.6이고 SIM_UDID로 바꾼다.

종료 코드:
  0 모두 통과   1 실패한 테스트가 있음   2 시작하지 못함
  3 결과로 쓸 수 없음(빌드 실패, 시간 초과, 고른 묶음에서 0개 실행)   4 패치를 되돌리지 못함
"""
import argparse
import collections
import difflib
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import traceback

PASSED, TESTS_FAILED, NOT_STARTED, NO_RESULT, NOT_RESTORED = range(5)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIM_LIB = os.path.join(ROOT, "scripts", "sim", "lib.sh")
TARGET = "SYKeyboardTests"
# 매달린 xcodebuild는 스스로 끝나지 않는다. 에이전트 셸 도구의 최대 제한(10분) 안에 끝나게 잡았다
DEFAULT_TIMEOUT = 540


class Stop(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def say(message=""):
    print(message, flush=True)


# MARK: - 임시 패치

def read_bytes(path):
    try:
        with open(path, "rb") as handle:
            return handle.read()
    except FileNotFoundError:
        return None


def write_bytes(path, content):
    if content is None:
        if os.path.exists(path):
            os.remove(path)
        return
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(content)


def patch_path(header):
    path = header[4:].split("\t")[0]
    if path.startswith('"'):  # git이 한글 경로를 "\\355\\225..."로 적은 것
        path = path.strip('"').encode().decode("unicode_escape").encode("latin1").decode()
    return None if path == "/dev/null" else re.sub(r"^[ab]/", "", path)


def parse_patch(patch):
    """패치를 (경로, 지우는 파일인지, [(@@ 줄의 번호, 이전 줄들, 이후 줄들)])로 나눈다."""
    lines = patch.decode("utf-8", "surrogateescape").split("\n")
    files, index = [], 0
    while index < len(lines):
        line = lines[index]
        if line.startswith(("rename from ", "copy from ", "Binary files ", "GIT binary patch")):
            raise Stop(NOT_STARTED, f"지원하지 않는 패치다: {line}")
        if line.startswith("--- ") and lines[index + 1:index + 2] and lines[index + 1].startswith("+++ "):
            old, new = patch_path(line), patch_path(lines[index + 1])
            path = new or old
            if path is None or (old and new and old != new) or os.path.isabs(path) or ".." in path.split("/"):
                raise Stop(NOT_STARTED, f"패치의 경로를 쓸 수 없다: {line} / {lines[index + 1]}")
            files.append((path, new is None, []))
            index += 2
            continue
        number = re.match(r"@@ -(\d+)", line)
        index += 1
        if not number or not files:
            continue
        body = []
        while index < len(lines) and not lines[index].startswith(("@@ ", "diff ")) and not (
                lines[index].startswith("--- ") and lines[index + 1:index + 2] and lines[index + 1].startswith("+++ ")):
            body.append(lines[index])
            index += 1
        while body and not body[-1]:  # 덩어리 뒤의 빈 줄은 문맥이 아니다
            body.pop()
        before, after, no_newline = [], [], set()
        for position, text in enumerate(body):
            kind = text[:1] or " "
            if kind == "\\":
                no_newline.add(body[position - 1][:1])
            if kind in " -":
                before.append(text[1:])
            if kind in " +":
                after.append(text[1:])
        # 파일 끝의 줄바꿈이 생기거나 없어지는 덩어리. 줄바꿈으로 끝나는 파일은 나누면 마지막이 빈 문자열이다
        if no_newline == {"-"}:
            after.append("")
        elif no_newline == {"+"}:
            before.append("")
        files[-1][2].append((int(number.group(1)), before, after))
    if not any(hunks for _, _, hunks in files):
        raise Stop(NOT_STARTED, "패치에서 바뀌는 내용을 찾지 못했다")
    return files


def patched_content(path, original, hunks):
    source = (original or b"").decode("utf-8", "surrogateescape").split("\n")
    edits = []
    for number, before, after in hunks:
        if before:
            found = [i for i in range(len(source) - len(before) + 1) if source[i:i + len(before)] == before]
            if number - 1 in found:
                start = number - 1
            elif len(found) == 1:
                start = found[0]
            else:
                where = f"{len(found)}곳({', '.join(str(i + 1) for i in found[:5])}행)과 맞는다" if found else "맞는 곳이 없다"
                raise Stop(NOT_STARTED, f"{path}: 문맥이 {where}: {before[0].strip()[:80]!r}")
        else:
            start = min(number, len(source) - 1)  # 문맥 없는 추가(-U0). 번호는 바로 앞줄이다
        edits.append((start, len(before), after))
    for start, count, after in sorted(edits, key=lambda edit: edit[0], reverse=True):
        source[start:start + count] = after
    return "\n".join(source).encode("utf-8", "surrogateescape")


class TemporaryPatch:
    """작업 폴더에 쓰기 전에 원본과 바뀔 내용을 모두 기록해, 어느 시점에 끊겨도 되돌릴 수 있게 한다."""

    def __init__(self, record_dir):
        self.record_dir = record_dir

    @property
    def is_recorded(self):
        return os.path.exists(os.path.join(self.record_dir, "files.json"))

    def apply(self, patch):
        files = self._compute(patch)
        shutil.rmtree(self.record_dir, ignore_errors=True)
        os.makedirs(self.record_dir)
        for index, (_, original, patched) in enumerate(files):
            for name, content in (("original", original), ("patched", patched)):
                if content is not None:
                    write_bytes(os.path.join(self.record_dir, f"{index}.{name}"), content)
        # files.json이 있으면 기록이 끝난 것이다. 쓰다가 끊긴 파일이 남지 않게 이름을 바꿔 넣는다
        listing = os.path.join(self.record_dir, "files.json")
        write_bytes(listing + ".tmp", json.dumps([path for path, _, _ in files]).encode())
        os.replace(listing + ".tmp", listing)
        for path, _, patched in files:
            write_bytes(os.path.join(ROOT, path), patched)
        return files

    def restore(self):
        """되돌린 경로와, 그사이 내용이 바뀌어 손대지 않은 경로를 돌려준다."""
        restored, conflicted = [], []
        with open(os.path.join(self.record_dir, "files.json"), encoding="utf-8") as handle:
            paths = json.load(handle)
        for index, path in enumerate(paths):
            original = read_bytes(os.path.join(self.record_dir, f"{index}.original"))
            patched = read_bytes(os.path.join(self.record_dir, f"{index}.patched"))
            target = os.path.join(ROOT, path)
            current = read_bytes(target)
            if current == patched:
                write_bytes(target, original)
            elif current != original:
                conflicted.append((path, os.path.join(self.record_dir, f"{index}.original")))
                continue
            restored.append(path)
        if not conflicted:
            shutil.rmtree(self.record_dir)
        return restored, conflicted

    @staticmethod
    def _compute(patch):
        """작업 폴더를 건드리지 않고 (경로, 원본, 바뀐 내용)을 만든다."""
        files = []
        for path, deleted, hunks in parse_patch(patch):
            original = read_bytes(os.path.join(ROOT, path))
            patched = patched_content(path, original, hunks)
            files.append((path, original, None if deleted else patched))
        if len({path for path, _, _ in files}) != len(files):
            raise Stop(NOT_STARTED, "한 파일의 변경은 한 곳에 모아 쓴다")
        return files


def patch_diff(files):
    lines = []
    for path, original, patched in files:
        before, after = [(content or b"").decode("utf-8", "replace").splitlines() for content in (original, patched)]
        lines += difflib.unified_diff(before, after, path, path + " (임시)", n=1, lineterm="")
    return lines


# MARK: - 시뮬레이터

def sim(function, *args):
    result = subprocess.run(["bash", "-c", 'source "$1"; shift; "$@"', "bash", SIM_LIB, function, *args],
                            capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else None


def clone_device(udid):
    state = sim("sim_device_state", udid)
    if state != "Shutdown":
        raise Stop(NOT_STARTED, f"꺼져 있는 기기만 복제할 수 있다({udid}: {state or '없는 기기'}). "
                                "다른 세션이 쓰는 중일 수 있으니 끄지 말고 SIM_UDID로 다른 기기를 지정한다")
    result = subprocess.run(["xcrun", "simctl", "clone", udid, f"SYKB run-tests {os.getpid()}"],
                            capture_output=True, text=True)
    if result.returncode != 0:
        raise Stop(NOT_STARTED, "기기를 복제하지 못했다: " + result.stderr.strip())
    return result.stdout.strip()


def delete_device(udid):
    subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True)
    result = subprocess.run(["xcrun", "simctl", "delete", udid], capture_output=True, text=True)
    if result.returncode != 0:
        say(f"✗ 복제 기기를 지우지 못했다. xcrun simctl delete {udid}: {result.stderr.strip()}")
    return result.returncode == 0


# MARK: - 결과

def result_json(bundle, *command):
    result = subprocess.run(["xcrun", "xcresulttool", "get", *command, "--path", bundle, "--compact"],
                            capture_output=True, text=True)
    try:
        return json.loads(result.stdout) if result.returncode == 0 else {}
    except ValueError:
        return {}


def test_cases(nodes):
    for node in nodes:
        if node.get("nodeType") == "Test Case":
            yield node.get("nodeIdentifier", node.get("name", "?")), node.get("result", "unknown")
        else:
            yield from test_cases(node.get("children", []))


def report(bundle, log, exit_code, suites):
    """결과를 출력하고 종료 코드를 정한다."""
    cases = list(test_cases(result_json(bundle, "test-results", "tests").get("testNodes", [])))
    counts = collections.Counter(result for _, result in cases)
    failures = result_json(bundle, "test-results", "summary").get("testFailures", [])
    empty = [suite for suite in suites if not any(name.startswith(suite + "/") for name, _ in cases)]

    if cases:
        labels = {"Passed": "통과", "Failed": "실패", "Skipped": "건너뜀", "Expected Failure": "예상한 실패"}
        say(" · ".join(f"{labels.get(result, result)} {count}" for result, count in counts.most_common()))
        for suite in suites:
            say(f"  {suite}: {sum(name.startswith(suite + '/') for name, _ in cases)}개")
    for failure in failures[:20]:
        say(f"✗ {failure.get('testIdentifierString') or failure.get('testName')}")
        say("    " + failure.get("failureText", "").strip().replace("\n", "\n    ")[:600])
    if len(failures) > 20:
        say(f"  … 실패 {len(failures) - 20}건 더 있음")

    if counts["Failed"]:
        return TESTS_FAILED
    if exit_code != 0:
        say(f"✗ 테스트 결과로 쓸 수 없다(xcodebuild 종료 코드 {exit_code})")
        errors = result_json(bundle, "build-results").get("errors", [])
        for error in errors[:10]:
            location = re.sub(r"^file://" + re.escape(ROOT) + "/", "", error.get("sourceURL", ""))
            line = re.search(r"StartingLineNumber=(\d+)", location)
            location = location.split("#")[0] + (f":{int(line.group(1)) + 1}" if line else "")
            say(f"  {location} {error.get('message', '').strip()}"[:400])
        if not errors and not failures:
            with open(log, encoding="utf-8", errors="replace") as handle:
                say("  " + "  ".join(collections.deque(handle, maxlen=8)).rstrip())
        say("  코드와 무관한 오류로 보이면 docs/agents/simulator-troubleshooting.md를 본다")
        return NO_RESULT
    if not cases or empty:
        say("✗ 실행된 테스트가 없다: " + (", ".join(empty) or "전체"))
        say("  @Suite의 표시 이름이 아니라 타입 이름을 쓴다. 함수 이름까지 붙이면 0개가 실행된다")
        return NO_RESULT
    return PASSED


# MARK: - 실행

def signal_group(process, number):
    try:
        os.killpg(process.pid, number)
    except (ProcessLookupError, PermissionError):
        pass  # 방금 끝난 프로세스 그룹이다. macOS는 이때 PermissionError를 낸다


def stop_process(process):
    for number in (signal.SIGTERM, signal.SIGKILL):
        if process.poll() is None:
            signal_group(process, number)
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass


def run(args, extra, state_dir):
    clone_record = os.path.join(state_dir, "clone")
    patch = TemporaryPatch(os.path.join(state_dir, "patch"))
    process = None
    code = NO_RESULT

    # 앞선 실행이 강제로 끊겨 남긴 것부터 정리한다. 잠금을 쥐고 있으므로 지금 쓰는 실행의 것이 아니다
    leftover_clone = read_bytes(clone_record)
    if leftover_clone and delete_device(leftover_clone.decode()):
        os.remove(clone_record)
        say("앞선 실행이 남긴 복제 기기를 지웠다")
    if patch.is_recorded and not restore(patch, "앞선 실행이 남긴 임시 패치를 되돌렸다"):
        return NOT_RESTORED

    out_dir = tempfile.mkdtemp(prefix=time.strftime("sykb-tests-%m%d-%H%M%S-"))
    log, bundle = os.path.join(out_dir, "xcodebuild.log"), os.path.join(out_dir, "result.xcresult")
    try:
        udid = sim("sim_udid")
        if not udid:
            raise Stop(NOT_STARTED, "기준 기기를 찾지 못했다. SIM_UDID로 지정한다")
        if args.patch:
            if args.patch == "-":
                content = sys.stdin.buffer.read()
            else:
                content = read_bytes(args.patch)
            if not content:
                raise Stop(NOT_STARTED, f"패치가 비어 있거나 없다: {args.patch}")
            diff = patch_diff(patch.apply(content))
            say("임시 패치:")
            say("\n".join("  " + line for line in diff[:60]) + ("\n  …" if len(diff) > 60 else ""))
        if args.clone:
            udid = clone_device(udid)
            write_bytes(clone_record, udid.encode())

        command = ["xcodebuild", "test", "-project", "SYKeyboard.xcodeproj", "-scheme", "SYKeyboard",
                   "-destination", f"platform=iOS Simulator,id={udid}", "-resultBundlePath", bundle,
                   # 기본값은 실패할 때 시스템 진단을 모으느라 결과가 나온 뒤에도 몇 분씩 끝나지 않는다
                   "-collect-test-diagnostics", "never",
                   *[f"-only-testing:{TARGET}/{suite}" for suite in args.suites], *extra]
        say(f"실행: {', '.join(args.suites) or '전체'} ({'복제 기기 ' if args.clone else ''}{udid}, 최대 {args.timeout}초)")
        started = time.monotonic()
        with open(log, "wb") as handle:
            process = subprocess.Popen(command, cwd=ROOT, stdin=subprocess.DEVNULL, stdout=handle,
                                       stderr=subprocess.STDOUT, start_new_session=True)
        try:
            exit_code = process.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            raise Stop(NO_RESULT, f"{args.timeout}초 안에 끝나지 않아 멈췄다. 처음부터 빌드하느라 그렇다면 --timeout으로 늘리고, "
                                  "매달린 것이면 docs/agents/simulator-troubleshooting.md를 본다")
        say(f"걸린 시간: {time.monotonic() - started:.0f}초")
        code = report(bundle, log, exit_code, args.suites)
    except Stop as stop:
        say(f"✗ {stop}")
        code = stop.code
    finally:
        # 정리하는 동안 다시 끊기지 않게 한다. 셸 도구가 작업을 중지하면 SIGTERM 약 1초 뒤에 강제로 끝나므로
        # 되돌리기를 먼저 하고, 못 지운 복제 기기는 다음 실행에 맡긴다
        for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(number, signal.SIG_IGN)
        if process and process.poll() is None:
            signal_group(process, signal.SIGTERM)
        if patch.is_recorded and not restore(patch, "임시 패치를 되돌렸다"):
            code = NOT_RESTORED
        if process:
            stop_process(process)
        clone = read_bytes(clone_record)
        if clone and delete_device(clone.decode()):
            os.remove(clone_record)
            say("복제 기기를 지웠다")
    if process:
        say(f"로그: {log}")
        say(f"결과: {bundle}")
    return code


def restore(patch, message):
    restored, conflicted = patch.restore()
    if restored:
        say(f"{message}: {', '.join(restored)}")
    for path, original in conflicted:
        say(f"✗ {path}: 실행하는 동안 내용이 바뀌어 되돌리지 않았다. 임시 패치가 섞여 있으니 직접 고친다")
        say(f"    넣기 직전 내용: {original}")
    if conflicted:
        say(f"  고친 뒤 기록을 지워야 다시 실행할 수 있다: rm -r \"{patch.record_dir}\"")
    return not conflicted


def main():
    own_args, extra = sys.argv[1:], []
    if "--" in own_args:
        split = own_args.index("--")
        own_args, extra = own_args[:split], own_args[split + 1:]
    parser = argparse.ArgumentParser(description="고른 테스트 묶음을 실행하고 결과만 짧게 보여 준다",
                                     epilog="-- 뒤의 인자는 xcodebuild에 그대로 넘긴다")
    parser.add_argument("suites", nargs="*", help="묶음의 타입 이름. 중첩 묶음은 바깥/안. 없으면 전체")
    parser.add_argument("--patch", metavar="파일", help="넣고 실행한 뒤 되돌릴 패치. -는 표준 입력")
    parser.add_argument("--clone", action="store_true", help="대상 기기를 복제해 실행하고 지운다")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT, metavar="초", help="기본 %(default)s")
    args = parser.parse_args(own_args)
    args.suites = [suite.strip("/") for suite in args.suites]

    state_dir = subprocess.run(["git", "rev-parse", "--absolute-git-dir"], cwd=ROOT, check=True,
                               capture_output=True, text=True).stdout.strip() + "/run-tests"
    os.makedirs(state_dir, exist_ok=True)

    def interrupted(number, _):
        raise Stop(NO_RESULT, f"{signal.Signals(number).name}을 받아 멈췄다")
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, interrupted)

    # 같은 작업 폴더에서 둘이 돌면 한쪽의 임시 패치가 다른 쪽 빌드에 들어간다
    with open(os.path.join(state_dir, "lock"), "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            say("✗ 이 작업 폴더에서 다른 run-tests.py가 실행 중이다. 끝난 뒤 다시 실행한다")
            return NOT_STARTED
        try:
            return run(args, extra, state_dir)
        except Stop as stop:
            say(f"✗ {stop}")
            return stop.code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:  # 처리하지 않은 예외의 종료 코드 1은 "테스트 실패"와 구분되지 않는다
        traceback.print_exc()
        sys.exit(NO_RESULT)
