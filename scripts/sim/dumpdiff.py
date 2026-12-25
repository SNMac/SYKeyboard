#!/usr/bin/env python3
"""heapdump TSV 세 개(A, B, C)에서 "A와 B 사이에 생겨 C까지 살아 있는 블록"을 클래스·크기별로 센다.

사용법: scripts/sim/dumpdiff.py <구간당 표시 횟수> A.tsv B.tsv C.tsv [--all] [--save <접두어> <그룹> …]
  그룹: 클래스 이름, 또는 객체가 아닌 블록은 "size:<바이트>".
  --all: 전체 개수가 늘지 않은 그룹도 표시한다.
  --save: 그 그룹의 남은 블록 주소를 <접두어>.<그룹>.txt로 저장한다(objdesc, ptr_refs의 입력).

클래스별 개수만 보는 heapdiff.py와 달리 남은 블록의 주소가 나온다. C까지 보는 것은 B를 찍을 때 아직
해제되지 않았을 뿐인 블록을 빼기 위해서다. 해제된 자리에 같은 종류의 블록이 다시 할당되면 남은 것으로
세어지므로, 기본으로는 전체 개수가 두 구간 모두 늘어난 그룹만 표시한다.
"""
import sys


def load(path):
    blocks = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            address, size, name = line.rstrip("\n").split("\t")
            size = int(size)
            if size >= (1 << 20):      # heapdump 자신의 출력 버퍼 같은 큰 블록은 뺀다
                continue
            blocks[int(address, 16)] = (size, name)
    return blocks


def group(size, name):
    return name if name else "size:%d" % size


def counts(blocks):
    out = {}
    for size, name in blocks.values():
        entry = out.setdefault(group(size, name), [0, 0])
        entry[0] += 1
        entry[1] += size
    return out


def main():
    args = sys.argv[1:]
    show_all = "--all" in args
    args = [arg for arg in args if arg != "--all"]
    save_prefix, save_groups = None, []
    if "--save" in args:
        index = args.index("--save")
        save_prefix, save_groups = args[index + 1], args[index + 2:]
        args = args[:index]
    if len(args) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    cycles = float(args[0])
    first, second, third = (load(path) for path in args[1:])

    born = {address: block for address, block in second.items() if first.get(address) != block}
    kept = {address: block for address, block in born.items() if third.get(address) == block}
    later = {address: block for address, block in third.items() if second.get(address) != block}
    totals = [{name: entry[0] for name, entry in counts(blocks).items()} for blocks in (first, second, third)]
    kept_counts, later_counts = counts(kept), counts(later)
    kept_bytes = sum(size for size, _ in kept.values())

    print("블록 수: %d -> %d -> %d" % (len(first), len(second), len(third)))
    print("A와 B 사이에 생긴 블록 %d개 중 C까지 남은 것 %d개 (%.1fKB, 1회당 %.2fKB)" % (
        len(born), len(kept), kept_bytes / 1024, kept_bytes / 1024 / cycles))
    if not show_all:
        print("전체 개수가 두 구간 모두 늘어난 그룹만 표시한다(전부 보려면 --all)")
    print("\n%-52s %10s %9s %9s   %-22s %s" % ("그룹", "남은 개수", "1회당 개", "1회당 B", "전체 개수 A→B→C", "B 뒤에 생긴 블록"))
    for name, (count, size) in sorted(kept_counts.items(), key=lambda item: -item[1][1]):
        if count < cycles * 0.4 and size < 2048:
            continue
        growth = [total.get(name, 0) for total in totals]
        if not show_all and not growth[0] < growth[1] < growth[2]:
            continue
        print("%-52s %10d %9.2f %9.0f   %-22s %d" % (
            name[:52], count, count / cycles, size / cycles,
            "%d→%d→%d" % tuple(total.get(name, 0) for total in totals), later_counts.get(name, [0, 0])[0]))

    for name in save_groups:
        path = "%s.%s.txt" % (save_prefix, name.replace(":", "_"))
        with open(path, "w", encoding="utf-8") as handle:
            for address, (size, block_name) in sorted(kept.items()):
                if group(size, block_name) == name:
                    handle.write("%x %d\n" % (address, size))
        print("저장: %s (%d개)" % (path, kept_counts.get(name, [0, 0])[0]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
