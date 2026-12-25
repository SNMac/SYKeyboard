#!/usr/bin/env python3
"""heapsnap JSON 여러 개를 찍은 순서대로 받아, 매 구간 늘어난 클래스와 크기 구간을 보여 준다.

사용법: scripts/sim/heapdiff.py <구간당 표시·숨김 횟수> a.json b.json [c.json ...]

한 구간만 늘어난 것은 첫 사용 때 한 번 생기는 할당일 수 있으므로 스냅샷을 셋 이상 찍어 매 구간 늘어난 것만 본다.
첫 스냅샷 전에 표시·숨김을 몇 번 돌려 두면 그런 할당이 미리 빠진다.
"""
import json
import sys


def rows(snaps, key):
    names = set()
    for snap in snaps:
        names |= set(snap[key])
    steps = len(snaps) - 1
    out = []
    for name in names:
        counts = [snap[key].get(name, [0, 0])[0] for snap in snaps]
        sizes = [snap[key].get(name, [0, 0])[1] for snap in snaps]
        count_steps = [counts[i + 1] - counts[i] for i in range(steps)]
        size_steps = [sizes[i + 1] - sizes[i] for i in range(steps)]
        out.append((name, counts, count_steps, size_steps))
    return out


def main():
    if len(sys.argv) < 4:
        print(__doc__, file=sys.stderr)
        return 2
    cycles = float(sys.argv[1])
    snaps = []
    for path in sys.argv[2:]:
        with open(path, encoding="utf-8") as handle:
            snaps.append(json.load(handle))
    steps = len(snaps) - 1
    megabyte = 1048576
    print("블록:", " -> ".join("%d개 %.1fMB" % (s["total"], s["totalBytes"] / megabyte) for s in snaps))
    print("객체:", " -> ".join("%d개 %.1fMB" % (s["objects"], s["objectBytes"] / megabyte) for s in snaps))

    for key, title in (("classes", "클래스"), ("sizes", "객체가 아닌 블록의 크기 구간(바이트)")):
        all_rows = rows(snaps, key)
        growing = [r for r in all_rows if all(d > 0 for d in r[2]) or all(d > 0 for d in r[3])]
        growing.sort(key=lambda r: -sum(r[3]))
        print("\n== %s: 매 구간 늘어난 것 %d개, 합계 %+.2fMB (전체 변화 %+.2fMB) ==" % (
            title, len(growing), sum(sum(r[3]) for r in growing) / megabyte, sum(sum(r[3]) for r in all_rows) / megabyte))
        print("%-58s %-22s %-26s %9s %9s" % ("이름", "개수", "구간별 증가", "1회당 개", "1회당 KB"))
        for name, counts, count_steps, size_steps in growing[:45]:
            print("%-58s %-22s %-26s %9.2f %9.2f" % (
                name[:58], "→".join(map(str, counts)), ",".join("%+d" % d for d in count_steps),
                sum(count_steps) / (cycles * steps), sum(size_steps) / (cycles * steps) / 1024))
    return 0


if __name__ == "__main__":
    sys.exit(main())
