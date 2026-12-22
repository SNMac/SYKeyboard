"""lldb 명령 모음: 키보드 확장 프로세스에 남는 블록을 주소 단위로 추적한다.

heapsnap.py가 클래스별 개수를 센다면, 이쪽은 어느 블록이 남았는지와 누가 만들었는지를 본다.
scripts/sim/probe.sh가 heapsnap.py와 함께 불러온다. 사용법은 docs/agents/simulator-keyboard-check.md에 있다.

  heapdump <out.tsv>                       모든 사용 블록을 "주소(hex) 크기 클래스이름" 줄로 저장한다. dumpdiff.py의 입력이다
  objdesc <주소 목록 파일> <out.txt>        각 주소의 클래스와 -description. NSXPCConnection은 상대 pid·서비스·인터페이스도 적는다
  viewchain <클래스 이름> <표본 수>         그 뷰 클래스 인스턴스의 window·superview 사슬·retainCount. 뷰 계층 밖에 남은 뷰를 찾는다
  oslogcats <주소 목록 파일|all> <out.tsv>  OS_os_log 객체의 subsystem·category를 읽는다. 인스턴스마다 생긴 category(#221)를 찾는다
  sidetables [out.txt]                     objc weak 표·refcount 표의 항목 수와 용량
  tracerun <초> <out.txt> [패턴 …]          중단점을 걸고 인자와 호출 스택을 기록하면서 프로세스를 돌린다(scripts/sim/trace.sh가 부른다)
        <초>가 지나거나 <out.txt>.stop 파일이 생기면 끝낸다.
        패턴이 os_log_create면 subsystem·category를 적고, 그 밖의 패턴은 함수 이름 정규식이다(작은따옴표로 감싼다).
        패턴이 없으면 os_log_create, XPC 연결, 입력 매니저 등록, lexicon 요청을 본다. 레지스터를 읽으므로 arm64 전용이다.

주소 목록 파일은 줄의 첫 칸이 16진수 주소다(dumpdiff.py --save, heapaddrs의 출력).
"""
import collections
import os
import shlex
import struct
import sys
import time

import lldb

sys.path.insert(0, os.path.dirname(__file__))
import heapsnap  # noqa: E402

DUMP_EXPR = heapsnap.PRELUDE + r"""
struct hd_t { u64 m_classes; u64 m_n; u64 m_names; u64 m_out; u64 m_cap; u64 m_cnt; u64 m_used; };
hd_t *hd_s = (hd_t *)calloc(1, sizeof(hd_t));
int hd_n = objc_getClassList(0, 0);
u64 *hd_classes = (u64 *)calloc(hd_n + 16, 8);
hd_n = objc_getClassList((void **)hd_classes, hd_n);
qsort(hd_classes, hd_n, 8, [](const void *hd_pa, const void *hd_pb) -> int {
    u64 hd_x = *(const u64 *)hd_pa, hd_y = *(const u64 *)hd_pb; return hd_x < hd_y ? -1 : (hd_x > hd_y ? 1 : 0); });
hd_s->m_classes = (u64)hd_classes; hd_s->m_n = hd_n; hd_s->m_cap = %dULL;
hd_s->m_out = (u64)calloc(hd_s->m_cap + 1, 24);
hd_s->m_used = (u64)calloc(hd_n + 16, 1);
hd_s->m_names = (u64)calloc(hd_n + 16, 8);
vm_address_t *hd_zones = 0; unsigned hd_num_zones = 0;
malloc_get_all_zones(0, task_peek, &hd_zones, &hd_num_zones);
for (unsigned hd_zi = 0; hd_zi < hd_num_zones; ++hd_zi) {
    const malloc_zone_t *hd_zone = (const malloc_zone_t *)hd_zones[hd_zi];
    if (hd_zone && hd_zone->introspect)
        hd_zone->introspect->enumerator(0, hd_s, 1, (vm_address_t)hd_zone, task_peek,
            [](task_t, void *hd_baton, unsigned, vm_range_t *hd_r, unsigned hd_count) -> void {
                hd_t *hd_q = (hd_t *)hd_baton;
                u64 *hd_cl = (u64 *)hd_q->m_classes; u64 *hd_o = (u64 *)hd_q->m_out; unsigned char *hd_u = (unsigned char *)hd_q->m_used;
                for (unsigned hd_i = 0; hd_i < hd_count; ++hd_i) {
                    u64 hd_a = hd_r[hd_i].address, hd_sz = hd_r[hd_i].size;
                    long hd_found = -1;
                    if (hd_sz >= 16) {
                        u64 hd_isa = *(u64 *)hd_a;
                        u64 hd_cands[2] = { hd_isa, hd_isa & 0x007ffffffffffff8ULL };
                        for (int hd_k = 0; hd_k < 2 && hd_found < 0; ++hd_k) {
                            u64 hd_c = hd_cands[hd_k];
                            if (hd_c < 0x100000000ULL) continue;
                            u64 hd_lo = 0, hd_hi = hd_q->m_n;
                            while (hd_lo < hd_hi) { u64 hd_mid = (hd_lo + hd_hi) / 2; if (hd_cl[hd_mid] < hd_c) hd_lo = hd_mid + 1; else hd_hi = hd_mid; }
                            if (hd_lo < hd_q->m_n && hd_cl[hd_lo] == hd_c) hd_found = (long)hd_lo;
                        }
                    }
                    if (hd_q->m_cnt < hd_q->m_cap) {
                        hd_o[hd_q->m_cnt * 3] = hd_a; hd_o[hd_q->m_cnt * 3 + 1] = hd_sz; hd_o[hd_q->m_cnt * 3 + 2] = (u64)(hd_found + 1);
                    }
                    hd_q->m_cnt++;
                    if (hd_found >= 0) hd_u[hd_found] = 1;
                }
            });
}
{
    unsigned char *hd_u2 = (unsigned char *)hd_s->m_used; u64 *hd_nm2 = (u64 *)hd_s->m_names;
    for (int hd_j = 0; hd_j < hd_n; ++hd_j) if (hd_u2[hd_j]) hd_nm2[hd_j] = (u64)class_getName((void *)hd_classes[hd_j]);
}
(unsigned long long)hd_s;
"""


def _read(process, addr, size):
    data = bytearray()
    err = lldb.SBError()
    off = 0
    while off < size:
        k = min(1 << 20, size - off)
        chunk = process.ReadMemory(addr + off, k, err)
        if err.Fail():
            raise RuntimeError(err.GetCString())
        data += chunk
        off += k
    return bytes(data)


def heapdump(debugger, command, result, internal_dict):
    out = command.strip()
    process, s = heapsnap._eval(debugger, DUMP_EXPR % 900000)
    classes_p, n, names_p, out_p, cap, cnt, used_p = heapsnap._read_u64s(process, s, 7)
    m = min(cnt, cap)
    data = _read(process, out_p, m * 24)
    names = heapsnap._read_u64s(process, names_p, n)
    cache = {}
    e = lldb.SBError()
    objs = 0
    with open(out, "w") as fh:
        for i in range(m):
            a, sz, ci = struct.unpack_from("<3Q", data, i * 24)
            name = ""
            if ci:
                name = cache.get(ci)
                if name is None:
                    p = names[ci - 1]
                    name = (process.ReadCStringFromMemory(p, 300, e) if p else "?") or "?"
                    cache[ci] = name
                objs += 1
            fh.write("%x\t%d\t%s\n" % (a, sz, name))
    heapsnap._free(debugger, [classes_p, names_p, out_p, used_p, s])
    result.AppendMessage("heapdump: 블록 %d개(기록 %d개), 객체 %d개 -> %s" % (cnt, m, objs, out))


def _addr_list(debugger, spec, cls):
    if spec != "all":
        return [int(line.split()[0], 16) for line in open(spec) if line.strip()]
    target = debugger.GetSelectedTarget()
    frame = target.GetProcess().GetSelectedThread().GetSelectedFrame()
    opts = lldb.SBExpressionOptions()
    opts.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    isa = frame.EvaluateExpression('void *objc_getClass(const char *); (unsigned long long)objc_getClass("%s");' % cls, opts).GetValueAsUnsigned()
    process, f = heapsnap._eval(debugger, heapsnap.ADDR_EXPR % (isa, 0, 20000))
    _isa, _size, _max, n, outp = heapsnap._read_u64s(process, f, 5)
    pairs = heapsnap._read_u64s(process, outp, 2 * min(n, 20000)) if n else ()
    heapsnap._free(debugger, [outp, f])
    return [pairs[i] for i in range(0, len(pairs), 2)]


def _cstr(process, addr, limit=160):
    if addr < 0x100000000 or addr > 0x7fffffffffff:
        return None
    e = lldb.SBError()
    raw = process.ReadMemory(addr, limit, e)
    if e.Fail() or not raw:
        raw = process.ReadMemory(addr, 32, e)
        if e.Fail() or not raw:
            return None
    end = raw.find(b"\x00")
    if end < 2:
        return None
    raw = raw[:end]
    if any(b < 32 or b > 126 for b in raw):
        return None
    return raw.decode("ascii")


def oslogcats(debugger, command, result, internal_dict):
    """OS_os_log는 오프셋 16·24의 포인터가 "<4바이트 머리>subsystem\\0category\\0" 블록을 가리킨다."""
    spec, out = command.split()
    process = debugger.GetSelectedTarget().GetProcess()
    addrs = _addr_list(debugger, spec, "OS_os_log")
    pairs = collections.Counter()
    with open(out, "w") as fh:
        for a in addrs:
            e = lldb.SBError()
            raw = process.ReadMemory(a, 32, e)
            if e.Fail():
                continue
            words = struct.unpack("<4Q", raw)
            found = ""
            for w in (words[3], words[2]):
                if w < 0x100000000 or w > 0x7fffffffffff:
                    continue
                blob = process.ReadMemory(w, 200, e)
                if e.Fail() or not blob:
                    blob = process.ReadMemory(w, 64, e)
                    if e.Fail() or not blob:
                        continue
                parts = blob[4:].split(b"\x00")
                if len(parts) >= 2 and len(parts[0]) >= 2 and all(32 <= c < 127 for c in parts[0] + parts[1]):
                    pairs[(parts[0].decode(), parts[1].decode())] += 1
                    found = "%s\t%s\tnames=%x" % (parts[0].decode(), parts[1].decode(), w)
                    break
            fh.write("%x\t%s\n" % (a, found))
    with_address = sum(count for (_, category), count in pairs.items() if "0x" in category)
    result.AppendMessage("oslogcats: %d개 중 %d개 읽음, subsystem·category 쌍 %d개, category에 0x가 든 것 %d개 -> %s" % (
        len(addrs), sum(pairs.values()), len(pairs), with_address, out))


def _ev(frame, expr, timeout=10):
    opts = lldb.SBExpressionOptions()
    opts.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    opts.SetTimeoutInMicroSeconds(timeout * 1000000)
    opts.SetUnwindOnError(True)
    opts.SetIgnoreBreakpoints(True)
    return frame.EvaluateExpression(expr, opts)


def objdesc(debugger, command, result, internal_dict):
    spec, out = command.split()
    target = debugger.GetSelectedTarget()
    process = target.GetProcess()
    frame = process.GetSelectedThread().GetSelectedFrame()
    addrs = [int(line.split()[0], 16) for line in open(spec) if line.strip()]
    with open(out, "w") as fh:
        for a in addrs:
            cls = _ev(frame, "const char *object_getClassName(void *); (const char *)object_getClassName((void *)%dULL);" % a).GetSummary() or ""
            cls = cls.strip('"')
            desc = _ev(frame, "(const char *)[[(id)%dULL description] UTF8String];" % a).GetSummary() or ""
            line = "%x\t%s\t%s" % (a, cls, desc[:300])
            if cls == "NSXPCConnection":
                pid = _ev(frame, "(int)[(id)%dULL processIdentifier];" % a).GetValueAsSigned()
                svc = _ev(frame, "(const char *)[(id)[(id)%dULL serviceName] UTF8String];" % a).GetSummary() or "nil"
                exp = _ev(frame, "const char *object_getClassName(void *); (const char *)object_getClassName((void *)[(id)%dULL exportedObject]);" % a).GetSummary() or ""
                ei = _ev(frame, "const char *protocol_getName(void *); (const char *)protocol_getName((void *)[(id)[(id)%dULL exportedInterface] protocol]);" % a).GetSummary() or ""
                ri = _ev(frame, "const char *protocol_getName(void *); (const char *)protocol_getName((void *)[(id)[(id)%dULL remoteObjectInterface] protocol]);" % a).GetSummary() or ""
                line += "\tpeerPid=%d svc=%s exportedObject=%s exportedProto=%s remoteProto=%s" % (pid, svc, exp, ei, ri)
            fh.write(line + "\n")
    result.AppendMessage("objdesc: %d개 -> %s" % (len(addrs), out))


def viewchain(debugger, command, result, internal_dict):
    """뷰 클래스 인스턴스가 window에 붙어 있는지와 superview 사슬을 본다. UIView 하위 클래스에만 쓴다."""
    parts = command.split()
    name, sample = parts[0], int(parts[1])
    target = debugger.GetSelectedTarget()
    frame = target.GetProcess().GetSelectedThread().GetSelectedFrame()
    isa = _ev(frame, 'void *objc_getClass(const char *); (unsigned long long)objc_getClass("%s");' % name).GetValueAsUnsigned()
    if not isa:
        result.AppendMessage("클래스를 찾지 못함: " + name)
        return
    process, f = heapsnap._eval(debugger, heapsnap.ADDR_EXPR % (isa, 0, 4000))
    _isa, _size, _max, n, outp = heapsnap._read_u64s(process, f, 5)
    pairs = heapsnap._read_u64s(process, outp, 2 * min(n, 4000)) if n else ()
    heapsnap._free(debugger, [outp, f])
    # 첫 워드가 우연히 isa와 같은 작은 블록을 빼려고, 클래스를 물어 같은 것만 남긴다
    addrs = [pairs[i] for i in range(0, len(pairs), 2) if _class_name(frame, pairs[i]) == name]

    def send(addr, selector):
        return _ev(frame, "(unsigned long long)[(id)%dULL %s];" % (addr, selector)).GetValueAsUnsigned()

    result.AppendMessage("viewchain: %s 인스턴스 %d개" % (name, len(addrs)))
    for a in addrs[:sample] + addrs[sample:][-sample:]:
        chain = []
        current = a
        for _ in range(12):
            parent = send(current, "superview")
            if not parent:
                break
            chain.append("%s<0x%x>" % (_class_name(frame, parent).split(".")[-1], parent))
            current = parent
        result.AppendMessage("0x%x window=%s rc=%d 사슬=%s" % (
            a, "있음" if send(a, "window") else "nil", send(a, "retainCount"), " > ".join(chain) or "(superview 없음)"))
    attached = sum(1 for a in addrs if send(a, "window"))
    result.AppendMessage("viewchain: window 있는 것 %d개 / window 없는 것 %d개" % (attached, len(addrs) - attached))


def _class_name(frame, addr):
    value = _ev(frame, "const char *object_getClassName(void *); (const char *)object_getClassName((void *)%dULL);" % addr)
    return (value.GetSummary() or "").strip('"')


# ---------------------------------------------------------------- tracerun

DEFAULT_TRACE_PATTERNS = (
    "os_log_create",
    r"^-\[NSXPCConnection (init|invalidate|dealloc)",
    r"^-\[TUIKeyboardInputManagerMux (add|remove)",
    r"^-\[UIInputViewController requestSupplementaryLexicon",
)

_T = {"fh": None, "hits": 0, "t0": 0.0, "by_class": collections.Counter()}


def _log(msg):
    fh = _T["fh"]
    if fh:
        fh.write("%8.3f %s\n" % (time.time() - _T["t0"], msg))
        fh.flush()


def _bt(frame, maxf):
    th = frame.GetThread()
    names = []
    for i in range(1, min(th.GetNumFrames(), maxf + 1)):
        f = th.GetFrameAtIndex(i)
        mod = f.GetModule().GetFileSpec().GetFilename() or "?"
        fn = f.GetFunctionName() or "?"
        names.append("%s`%s" % (mod, fn[:110]))
    return " <- ".join(names)


def bp_oslog(frame, bp_loc, extra_args, internal_dict):
    _T["hits"] += 1
    process = frame.GetThread().GetProcess()
    x0 = frame.FindRegister("x0").GetValueAsUnsigned()
    x1 = frame.FindRegister("x1").GetValueAsUnsigned()
    e = lldb.SBError()
    sub = process.ReadCStringFromMemory(x0, 200, e) if x0 else None
    cat = process.ReadCStringFromMemory(x1, 200, e) if x1 else None
    _log("os_log_create sub=%s cat=%s | %s" % (sub, cat, _bt(frame, 7)))
    return False


def _readable(name):
    """_TtC14SYKeyboardCore11SpaceButton → SYKeyboardCore.SpaceButton. 그 밖의 이름은 그대로 둔다"""
    if not name.startswith("_TtC"):
        return name
    rest, parts = name[4:], []
    while rest[:1].isdigit():
        digits = len(rest) - len(rest.lstrip("0123456789"))
        end = digits + int(rest[:digits])
        parts.append(rest[digits:end])
        rest = rest[end:]
    return name if rest or not parts else ".".join(parts)


def _self_class(target, process, addr):
    """중단점 안에서 객체의 실제 클래스 이름을 읽는다. 표현식을 돌리지 않고 isa가 가리키는 클래스의 심볼로 찾는다.
    KVO처럼 실행 중에 만들어져 심볼이 없는 클래스는 심볼이 있는 상위 클래스를 "(하위)"를 붙여 적는다"""
    e = lldb.SBError()
    cls = process.ReadPointerFromMemory(addr, e) & 0x007ffffffffffff8 if addr else 0
    for depth in range(8):
        if e.Fail() or not cls:
            break
        symbol = target.ResolveLoadAddress(cls).GetSymbol()
        name = symbol.GetName() or ""
        if symbol.GetType() in (lldb.eSymbolTypeObjCClass, lldb.eSymbolTypeObjCMetaClass) or "metadata for " in name:
            return _readable(name.split("metadata for ")[-1]) + ("(하위)" if depth else "")
        cls = process.ReadPointerFromMemory(cls + 8, e)
    return "?"


def bp_objc(frame, bp_loc, extra_args, internal_dict):
    _T["hits"] += 1
    process = frame.GetThread().GetProcess()
    x0 = frame.FindRegister("x0").GetValueAsUnsigned()
    fn = frame.GetFunctionName() or "?"
    x2 = frame.FindRegister("x2").GetValueAsUnsigned()
    cls = _self_class(process.GetTarget(), process, x0)
    _T["by_class"][(fn, cls)] += 1
    _log("%s self=%s<0x%x> arg=0x%x | %s" % (fn, cls, x0, x2, _bt(frame, 14)))
    return False


def tracerun(debugger, command, result, internal_dict):
    parts = shlex.split(command)
    secs, out, patterns = float(parts[0]), parts[1], parts[2:] or list(DEFAULT_TRACE_PATTERNS)
    target = debugger.GetSelectedTarget()
    process = target.GetProcess()
    _T["fh"] = open(out, "w")
    _T["hits"] = 0
    _T["by_class"].clear()
    _T["t0"] = time.time()
    bps = []
    for pattern in patterns:
        if pattern == "os_log_create":
            bp = target.BreakpointCreateByName("os_log_create", "libsystem_trace.dylib")
            bp.SetScriptCallbackFunction("resprobe.bp_oslog")
        else:
            bp = target.BreakpointCreateByRegex(pattern)
            bp.SetScriptCallbackFunction("resprobe.bp_objc")
        bps.append(bp)
    _log("breakpoints: " + ", ".join("%s(loc %d)" % (pattern, bp.GetNumLocations()) for pattern, bp in zip(patterns, bps)))
    debugger.SetAsync(True)
    listener = debugger.GetListener()
    process.Continue()
    _log("READY")
    deadline = time.time() + secs
    ev = lldb.SBEvent()
    while time.time() < deadline and not os.path.exists(out + ".stop"):
        listener.WaitForEvent(1, ev)
    process.SendAsyncInterrupt()
    end = time.time() + 30
    while process.GetState() != lldb.eStateStopped and time.time() < end:
        listener.WaitForEvent(1, ev)
    debugger.SetAsync(False)
    for b in bps:
        target.BreakpointDelete(b.GetID())
    _log("DONE hits=%d state=%d" % (_T["hits"], process.GetState()))
    _T["fh"].close()
    _T["fh"] = None
    result.AppendMessage("tracerun: 중단점 %d회 기록 -> %s (state=%d)" % (_T["hits"], out, process.GetState()))
    for (fn, cls), n in _T["by_class"].most_common(20):
        result.AppendMessage("tracerun: %4d회 %s self=%s" % (n, fn, cls))


def sidetables(debugger, command, result, internal_dict):
    """objc SideTablesMap(64줄)의 weak 표·refcount 표 항목 수와 용량을 읽는다. SideTable 64바이트:
    +8 refcnt 버킷 포인터, +16 NumEntries(u32), +20 NumTombstones(u32), +24 NumBuckets(u32),
    +32 weak_entries 포인터, +40 num_entries, +48 mask, +56 max_hash_displacement"""
    target = debugger.GetSelectedTarget()
    process = target.GetProcess()
    base = 0
    for m in target.module_iter():
        if "libobjc" in (m.GetFileSpec().GetFilename() or ""):
            for sym in m:
                if "SideTablesMap" in (sym.GetName() or ""):
                    base = sym.GetStartAddress().GetLoadAddress(target)
                    break
    if not base:
        result.AppendMessage("SideTablesMap 심볼을 찾지 못함")
        return
    raw = _read(process, base, 64 * 64)
    weak_n = weak_cap = ref_n = ref_cap = 0
    hist = {}
    for i in range(64):
        st = raw[i * 64:(i + 1) * 64]
        rn, rt, rb = struct.unpack_from("<3I", st, 16)
        wp, wn, wm, wd = struct.unpack_from("<4Q", st, 32)
        cap = (wm + 1) if wp else 0
        weak_n += wn
        weak_cap += cap
        ref_n += rn
        ref_cap += rb
        hist[cap] = hist.get(cap, 0) + 1
    msg = "sidetables: weak 항목 %d개 / 용량 %d칸 (줄별 용량 분포 %s), refcount 항목 %d개 / 버킷 %d칸" % (
        weak_n, weak_cap, ", ".join("%d칸×%d" % (k, v) for k, v in sorted(hist.items())), ref_n, ref_cap)
    result.AppendMessage(msg)
    if command.strip():
        open(command.strip(), "a").write(msg + "\n")


def __lldb_init_module(debugger, internal_dict):
    for name in ("heapdump", "objdesc", "viewchain", "oslogcats", "sidetables", "tracerun"):
        debugger.HandleCommand("command script add -o -f resprobe.%s %s" % (name, name))
