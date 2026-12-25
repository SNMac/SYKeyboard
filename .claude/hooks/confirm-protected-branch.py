#!/usr/bin/env python3
"""Claude Code PreToolUse hook(Bash): develop·main에 커밋하거나 push하려 하면 진행 전에 사용자 확인을 묻는다.

막지는 않는다. 브랜치를 착각한 커밋과 push를 사람 확인으로 걸러 내려는 것이다.
명령 문자열을 가볍게 해석하므로 `bash -c '…'`나 `$(…)` 안의 git 호출은 보지 못한다.

확인:
  echo '{"cwd":"<저장소 경로>","tool_input":{"command":"git push origin HEAD:develop"}}' \
    | .claude/hooks/confirm-protected-branch.py
"""
import json
import os
import re
import shlex
import subprocess
import sys

PROTECTED = ("develop", "main")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n(?:.*?\n)?[ \t]*\2[ \t]*(?=\n|$)", re.DOTALL)
OPERATOR_CHARS = set("();<>|&\n")
LEADING_WORDS = {"!", "{", "then", "do", "else", "if", "while", "time", "exec", "command", "env", "nohup", "rtk", "proxy"}
GIT_OPTIONS_WITH_VALUE = {"-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--super-prefix"}
BRANCH_CREATING_FLAGS = {"-c", "-C", "-b", "-B"}
FALLBACK = re.compile(r"\bgit\b[^\n;|&]*?\b(commit|push)\b([^\n;|&]*)")


def current_branch(directory):
    try:
        result = subprocess.run(["git", "-C", directory, "branch", "--show-current"],
                                capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return ""
    return result.stdout.strip() if result.returncode == 0 else ""


def upstream_branch(directory):
    try:
        result = subprocess.run(["git", "-C", directory, "rev-parse", "--abbrev-ref", "@{upstream}"],
                                capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return ""
    return result.stdout.strip().split("/", 1)[-1] if result.returncode == 0 else ""


def simple_commands(command):
    """명령을 연산자와 줄바꿈으로 나눈 토큰 목록들. 따옴표가 맞지 않으면 ValueError."""
    lexer = shlex.shlex(HEREDOC.sub(r"\3", command), posix=True, punctuation_chars="".join(OPERATOR_CHARS))
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    current = []
    for token in lexer:
        if set(token) <= OPERATOR_CHARS:
            if current:
                yield current
            current = []
        else:
            current.append(token)
    if current:
        yield current


def push_reason(args, directory, branch):
    if "--dry-run" in args or "-n" in args:
        return None
    if "--all" in args or "--mirror" in args:
        return "모든 브랜치를 push하려 한다"
    positional = [arg for arg in args if not arg.startswith("-")]
    refspecs = positional[1:]
    if refspecs:
        targets = []
        for refspec in refspecs:
            target = refspec.lstrip("+").rsplit(":", 1)[-1]
            target = target[len("refs/heads/"):] if target.startswith("refs/heads/") else target
            targets.append(branch if target in ("HEAD", "@") else target)
    else:
        targets = [branch, upstream_branch(directory)]
    hit = next((target for target in targets if target in PROTECTED), None)
    if hit is None:
        return None
    forced = any(arg in ("-f", "--force") or arg.startswith("--force-with-lease") for arg in args)
    return "`%s`에 %spush하려 한다" % (hit, "강제 " if forced else "")


def reasons_for(command, cwd):
    directory = cwd
    switched = {}
    found = []
    for tokens in simple_commands(command):
        while tokens and (tokens[0] in LEADING_WORDS or re.match(r"^\w+=", tokens[0])):
            tokens = tokens[1:]
        if len(tokens) >= 2 and tokens[0] == "cd":
            directory = os.path.normpath(os.path.join(directory, os.path.expanduser(tokens[1])))
            continue
        if not tokens or tokens[0] != "git":
            continue
        target_dir = directory
        index = 1
        while index < len(tokens) and tokens[index].startswith("-"):
            if tokens[index] == "-C" and index + 1 < len(tokens):
                target_dir = os.path.normpath(os.path.join(target_dir, os.path.expanduser(tokens[index + 1])))
                index += 2
            elif tokens[index] in GIT_OPTIONS_WITH_VALUE:
                index += 2
            else:
                index += 1
        if index >= len(tokens):
            continue
        subcommand, args = tokens[index], tokens[index + 1:]
        branch = switched.get(target_dir) or current_branch(target_dir)
        if subcommand in ("switch", "checkout") and "--" not in args:
            # 같은 명령 안에서 브랜치를 옮긴 뒤의 커밋은 옮긴 브랜치로 본다
            names = [arg for position, arg in enumerate(args)
                     if not arg.startswith("-") and (position == 0 or args[position - 1] not in ("--orphan",))]
            created = [args[position + 1] for position, arg in enumerate(args[:-1]) if arg in BRANCH_CREATING_FLAGS]
            if created or names:
                switched[target_dir] = (created or names)[0]
        elif subcommand == "commit":
            if branch in PROTECTED and "--dry-run" not in args:
                found.append("`%s`에 커밋하려 한다" % branch)
        elif subcommand == "push":
            reason = push_reason(args, target_dir, branch)
            if reason:
                found.append(reason)
    return found


def fallback_reasons(command, cwd):
    """따옴표가 맞지 않아 해석하지 못한 명령은 글자만 보고 넓게 잡는다."""
    found = []
    branch = current_branch(cwd)
    for match in FALLBACK.finditer(command):
        action, rest = match.group(1), match.group(2)
        mentioned = next((name for name in PROTECTED if re.search(r"\b%s\b" % name, rest)), None)
        if branch in PROTECTED:
            found.append("`%s`에 %s하려 한다" % (branch, "커밋" if action == "commit" else "push"))
        elif action == "push" and mentioned:
            found.append("`%s`에 push하려 한다" % mentioned)
    return found


def main():
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return 0
    command = (payload.get("tool_input") or {}).get("command") or ""
    if "git" not in command:
        return 0
    cwd = payload.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    try:
        found = reasons_for(command, cwd)
    except ValueError:
        found = fallback_reasons(command, cwd)
    if not found:
        return 0
    reason = "; ".join(dict.fromkeys(found)) + ". 의도한 브랜치인지 확인한다."
    json.dump({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "ask",
        "permissionDecisionReason": reason,
    }}, sys.stdout, ensure_ascii=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
