"""lldb 명령: 붙어 있는 프로세스의 malloc 사용 블록을 클래스별·크기별로 센다.

`leaks`·`heap`·`vmmap`은 시뮬레이터의 키보드 확장 프로세스에 붙지 않지만 lldb는 붙는다.
보통은 scripts/sim/heapsnap.sh로 부른다. lldb 안에서 직접 쓰려면:

  command script import scripts/sim/heapsnap.py
  heapsnap <out.json>                                  클래스별 개수·바이트, 객체가 아닌 블록은 크기 구간별
  heapaddrs <클래스 이름|size:N> <최대 개수> <out.txt>   해당 블록의 주소 목록. ptr_refs로 보유자를 따라갈 때 쓴다

프로세스 안에서 표현식 하나로 zone을 순회하므로 수십만 블록도 1초 안팎에 끝난다.
Swift 클래스는 모듈 이름까지 붙여 적는다(SYKeyboardCore.SpaceButton).
"""
import json
import struct

import lldb

PRELUDE = r"""
typedef unsigned long long u64;
typedef unsigned natural_t;
typedef u64 vm_size_t;
typedef u64 vm_address_t;
typedef natural_t task_t;
typedef int kern_return_t;
typedef struct vm_range_t { vm_address_t address; vm_size_t size; } vm_range_t;
typedef kern_return_t (*memory_reader_t)(task_t, vm_address_t, vm_size_t, void **);
typedef void (*vm_range_recorder_t)(task_t, void *, unsigned, vm_range_t *, unsigned);
typedef struct malloc_introspection_t {
    kern_return_t (*enumerator)(task_t, void *, unsigned, vm_address_t, memory_reader_t, vm_range_recorder_t);
} malloc_introspection_t;
typedef struct malloc_zone_t { void *reserved1[12]; struct malloc_introspection_t *introspect; } malloc_zone_t;
kern_return_t malloc_get_all_zones(task_t, memory_reader_t, vm_address_t **, unsigned *);
void *malloc(unsigned long);
void *calloc(unsigned long, unsigned long);
void qsort(void *, unsigned long, unsigned long, int (*)(const void *, const void *));
int objc_getClassList(void **, int);
const char *class_getName(void *);
memory_reader_t task_peek = [](task_t, vm_address_t hs_remote, vm_size_t, void **hs_local) -> kern_return_t {
    *hs_local = (void *)hs_remote;
    return 0;
};
"""

SNAP_EXPR = PRELUDE + r"""
struct hs_snap_t { u64 m_classes; u64 m_n; u64 m_cnt; u64 m_bytes; u64 m_names; u64 m_total; u64 m_totalBytes; u64 m_zones; u64 m_err;
                   u64 m_scnt[130]; u64 m_sbytes[130]; };
hs_snap_t *hs_s = (hs_snap_t *)calloc(1, sizeof(hs_snap_t));
int hs_n = objc_getClassList(0, 0);
u64 *hs_classes = (u64 *)calloc(hs_n + 16, 8);
hs_n = objc_getClassList((void **)hs_classes, hs_n);
qsort(hs_classes, hs_n, 8, [](const void *hs_pa, const void *hs_pb) -> int {
    u64 hs_x = *(const u64 *)hs_pa, hs_y = *(const u64 *)hs_pb; return hs_x < hs_y ? -1 : (hs_x > hs_y ? 1 : 0); });
hs_s->m_classes = (u64)hs_classes; hs_s->m_n = hs_n;
hs_s->m_cnt = (u64)calloc(hs_n + 16, 8); hs_s->m_bytes = (u64)calloc(hs_n + 16, 8); hs_s->m_names = (u64)calloc(hs_n + 16, 8);
vm_address_t *hs_zones = 0; unsigned hs_num_zones = 0;
hs_s->m_err = (u64)(kern_return_t)malloc_get_all_zones(0, task_peek, &hs_zones, &hs_num_zones);
hs_s->m_zones = hs_num_zones;
for (unsigned hs_zi = 0; hs_zi < hs_num_zones; ++hs_zi) {
    const malloc_zone_t *hs_zone = (const malloc_zone_t *)hs_zones[hs_zi];
    if (hs_zone && hs_zone->introspect)
        hs_zone->introspect->enumerator(0, hs_s, 1, (vm_address_t)hs_zone, task_peek,
            [](task_t, void *hs_baton, unsigned, vm_range_t *hs_r, unsigned hs_count) -> void {
                hs_snap_t *hs_q = (hs_snap_t *)hs_baton;
                u64 *hs_cl = (u64 *)hs_q->m_classes; u64 *hs_ct = (u64 *)hs_q->m_cnt; u64 *hs_by = (u64 *)hs_q->m_bytes;
                for (unsigned hs_i = 0; hs_i < hs_count; ++hs_i) {
                    u64 hs_a = hs_r[hs_i].address, hs_sz = hs_r[hs_i].size;
                    hs_q->m_total++; hs_q->m_totalBytes += hs_sz;
                    long hs_found = -1;
                    if (hs_sz >= 16) {
                        u64 hs_isa = *(u64 *)hs_a;
                        u64 hs_cands[2] = { hs_isa, hs_isa & 0x007ffffffffffff8ULL };
                        for (int hs_k = 0; hs_k < 2 && hs_found < 0; ++hs_k) {
                            u64 hs_c = hs_cands[hs_k];
                            if (hs_c < 0x100000000ULL) continue;
                            u64 hs_lo = 0, hs_hi = hs_q->m_n;
                            while (hs_lo < hs_hi) { u64 hs_mid = (hs_lo + hs_hi) / 2; if (hs_cl[hs_mid] < hs_c) hs_lo = hs_mid + 1; else hs_hi = hs_mid; }
                            if (hs_lo < hs_q->m_n && hs_cl[hs_lo] == hs_c) hs_found = (long)hs_lo;
                        }
                    }
                    if (hs_found >= 0) { hs_ct[hs_found]++; hs_by[hs_found] += hs_sz; }
                    else {
                        unsigned hs_bk = hs_sz <= 1024 ? (unsigned)((hs_sz + 15) / 16) : 65 + (63 - __builtin_clzll(hs_sz));
                        if (hs_bk > 129) hs_bk = 129;
                        hs_q->m_scnt[hs_bk]++; hs_q->m_sbytes[hs_bk] += hs_sz;
                    }
                }
            });
}
{
    u64 *hs_ct2 = (u64 *)hs_s->m_cnt; u64 *hs_nm2 = (u64 *)hs_s->m_names;
    for (int hs_j = 0; hs_j < hs_n; ++hs_j) if (hs_ct2[hs_j]) hs_nm2[hs_j] = (u64)class_getName((void *)hs_classes[hs_j]);
}
(unsigned long long)hs_s;
"""

ADDR_EXPR = PRELUDE + r"""
struct hs_find_t { u64 m_isa; u64 m_size; u64 m_max; u64 m_n; u64 m_out; };
hs_find_t *hs_f = (hs_find_t *)calloc(1, sizeof(hs_find_t));
hs_f->m_isa = %dULL; hs_f->m_size = %dULL; hs_f->m_max = %dULL;
hs_f->m_out = (u64)calloc(hs_f->m_max + 1, 16);
vm_address_t *hs_zones = 0; unsigned hs_num_zones = 0;
malloc_get_all_zones(0, task_peek, &hs_zones, &hs_num_zones);
for (unsigned hs_zi = 0; hs_zi < hs_num_zones; ++hs_zi) {
    const malloc_zone_t *hs_zone = (const malloc_zone_t *)hs_zones[hs_zi];
    if (hs_zone && hs_zone->introspect)
        hs_zone->introspect->enumerator(0, hs_f, 1, (vm_address_t)hs_zone, task_peek,
            [](task_t, void *hs_baton, unsigned, vm_range_t *hs_r, unsigned hs_count) -> void {
                hs_find_t *hs_g = (hs_find_t *)hs_baton; u64 *hs_o = (u64 *)hs_g->m_out;
                for (unsigned hs_i = 0; hs_i < hs_count; ++hs_i) {
                    u64 hs_a = hs_r[hs_i].address, hs_sz = hs_r[hs_i].size;
                    if (hs_sz < 16) continue;
                    bool hs_hit;
                    if (hs_g->m_isa) { u64 hs_isa = *(u64 *)hs_a; hs_hit = (hs_isa == hs_g->m_isa) || ((hs_isa & 0x007ffffffffffff8ULL) == hs_g->m_isa); }
                    else hs_hit = (hs_sz == hs_g->m_size);
                    if (hs_hit) { if (hs_g->m_n < hs_g->m_max) { hs_o[hs_g->m_n * 2] = hs_a; hs_o[hs_g->m_n * 2 + 1] = hs_sz; } hs_g->m_n++; }
                }
            });
}
(unsigned long long)hs_f;
"""


def _eval(debugger, expr):
    target = debugger.GetSelectedTarget()
    process = target.GetProcess()
    frame = process.GetSelectedThread().GetSelectedFrame()
    opts = lldb.SBExpressionOptions()
    opts.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    opts.SetTimeoutInMicroSeconds(40 * 1000000)
    opts.SetTryAllThreads(True)
    opts.SetUnwindOnError(True)
    opts.SetIgnoreBreakpoints(True)
    v = frame.EvaluateExpression(expr, opts)
    if v.GetError().Fail():
        raise RuntimeError(v.GetError().GetCString())
    return process, v.GetValueAsUnsigned()


def _read_u64s(process, addr, count):
    err = lldb.SBError()
    data = process.ReadMemory(addr, count * 8, err)
    if err.Fail():
        raise RuntimeError(err.GetCString())
    return struct.unpack("<%dQ" % count, data)


def _free(debugger, addrs):
    target = debugger.GetSelectedTarget()
    frame = target.GetProcess().GetSelectedThread().GetSelectedFrame()
    opts = lldb.SBExpressionOptions()
    opts.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    stmts = "void free(void *); " + " ".join("free((void *)%dULL);" % a for a in addrs if a) + " 0;"
    frame.EvaluateExpression(stmts, opts)


def heapsnap(debugger, command, result, internal_dict):
    out = command.strip()
    process, s = _eval(debugger, SNAP_EXPR)
    head = _read_u64s(process, s, 9 + 260)
    classes_p, n, cnt_p, bytes_p, names_p, total, total_bytes, zones, err = head[:9]
    scnt = head[9:139]
    sbytes = head[139:269]
    cnt = _read_u64s(process, cnt_p, n)
    byt = _read_u64s(process, bytes_p, n)
    names = _read_u64s(process, names_p, n)
    cls = {}
    e = lldb.SBError()
    for i in range(n):
        if cnt[i]:
            name = process.ReadCStringFromMemory(names[i], 300, e) if names[i] else "?"
            c = cls.setdefault(name or "?", [0, 0])
            c[0] += cnt[i]
            c[1] += byt[i]
    sizes = {}
    for bk in range(130):
        if scnt[bk]:
            label = "%d" % (bk * 16) if bk <= 64 else "2^%d" % (bk - 65)
            sizes[label] = [scnt[bk], sbytes[bk]]
    _free(debugger, [classes_p, cnt_p, bytes_p, names_p, s])
    obj_n = sum(v[0] for v in cls.values())
    obj_b = sum(v[1] for v in cls.values())
    json.dump({"total": total, "totalBytes": total_bytes, "zones": zones, "err": err, "classCount": n,
               "objects": obj_n, "objectBytes": obj_b, "classes": cls, "sizes": sizes}, open(out, "w"))
    result.AppendMessage("heapsnap: 블록 %d개 %.1fMB (객체 %d개 %.1fMB), zone %d개, 클래스 %d개 -> %s" % (
        total, total_bytes / 1048576.0, obj_n, obj_b / 1048576.0, zones, n, out))


def heapaddrs(debugger, command, result, internal_dict):
    parts = command.split()
    what, maxn, out = parts[0], int(parts[1]), parts[2]
    isa, size = 0, 0
    if what.startswith("size:"):
        size = int(what[5:])
    else:
        target = debugger.GetSelectedTarget()
        frame = target.GetProcess().GetSelectedThread().GetSelectedFrame()
        opts = lldb.SBExpressionOptions()
        opts.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
        v = frame.EvaluateExpression('void *objc_getClass(const char *); (unsigned long long)objc_getClass("%s");' % what, opts)
        isa = v.GetValueAsUnsigned()
        if not isa:
            result.AppendMessage("클래스를 찾지 못함: " + what)
            return
    process, f = _eval(debugger, ADDR_EXPR % (isa, size, maxn))
    _isa, _size, _max, n, outp = _read_u64s(process, f, 5)
    pairs = _read_u64s(process, outp, 2 * min(n, maxn)) if n else ()
    _free(debugger, [outp, f])
    with open(out, "w") as fh:
        for i in range(0, len(pairs), 2):
            fh.write("0x%x %d\n" % (pairs[i], pairs[i + 1]))
    result.AppendMessage("heapaddrs %s: %d개 중 %d개 기록 -> %s" % (what, n, len(pairs) // 2, out))


def __lldb_init_module(debugger, internal_dict):
    debugger.HandleCommand("command script add -o -f heapsnap.heapsnap heapsnap")
    debugger.HandleCommand("command script add -o -f heapsnap.heapaddrs heapaddrs")
