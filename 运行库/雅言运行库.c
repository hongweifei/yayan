/*
 * 雅言运行库
 * 由雅言编译器内嵌到生成的 C 源码开头，随程序一同编译。
 * 值模型：空、数（双精度）、整数（三十二位有符号）、字节（八位无符号）、
 * 文（UTF-8 字符串）、真伪、表、枚举。
 * 内存管理：引用计数负责常规回收，循环收集器负责回收循环引用。
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <limits.h>
#include <time.h>

#ifdef _WIN32
#include <windows.h>
#endif

typedef struct yy_obj yy_obj;
typedef struct yy_string yy_string;
typedef struct yy_array yy_array;
typedef struct yy_value yy_value;

enum
{
    YY_KONG = 0,
    YY_SHU,
    YY_ZHENG,
    YY_ZIJIE,
    YY_WEN,
    YY_ZHENWEI,
    YY_BIAO,
    YY_MEI
};

struct yy_obj
{
    int rc;
    int kind;
    int gc_internal;
    unsigned gc_gen;
    int root_index;
    yy_obj *prev_all;
    yy_obj *next_all;
};

struct yy_string
{
    yy_obj h;
    size_t cap;
    size_t len;
    char data[];
};

struct yy_array
{
    yy_obj h;
    int len;
    int cap;
    yy_value *items;
    const char *record_name;
    int is_map;
    int *map_slots;
    int map_cap;
};

struct yy_value
{
    int kind;
    double num;
    int32_t integer;
    const char *text;
    yy_obj *owner;
    int boolean;
    yy_array *array;
    const char *enum_name;
    const char *enum_case;
    int enum_order;
};

static int yy_line = 1;
static int yy_column = 0;
static const char *yy_file = "";
#define YY_CALL_STACK_MAX 64
typedef struct
{
    const char *name;
    const char *file;
    int line;
    int column;
} yy_call_frame;
static yy_call_frame yy_call_stack[YY_CALL_STACK_MAX];
static int yy_call_depth = 0;
static int yy_call_overflow = 0;
static yy_obj *yy_gc_objects = NULL;
/* 对象栈保留四千零九十六项的容量；更深的栈用完即整块释放。 */
#define YY_OBJ_STACK_KEEP 4096
static yy_obj **yy_mark_stack = NULL;
static size_t yy_mark_len = 0;
static size_t yy_mark_cap = 0;
static yy_obj **yy_destroy_stack = NULL;
static size_t yy_destroy_len = 0;
static size_t yy_destroy_cap = 0;
static int yy_destroying = 0;
static yy_value **yy_scope_slots = NULL;
static size_t yy_scope_count = 0;
static size_t yy_scope_cap = 0;
static yy_value **yy_globals = NULL;
static size_t yy_global_count = 0;
static size_t yy_global_cap = 0;
static int yy_collecting = 0;
static int yy_gc_pause = 0;
static size_t yy_cycle_hints = 0;
static unsigned yy_gc_generation = 0;
static int yy_inited = 0;
static long yy_gc_object_count = 0;
static long yy_live_strings = 0;

/* 根表存放所有带外部引用的堆对象，收集从这张表出发，不再全堆扫描找根。 */
static yy_obj **yy_roots = NULL;
static size_t yy_root_count = 0;
static size_t yy_root_cap = 0;

static yy_value yy_retain(yy_value v);
static void yy_root_sync(yy_obj *o);
static void yy_release(yy_value v);
static void yy_destroy(yy_obj *o);
static void yy_collect_cycles(void);
yy_value yy_add(yy_value a, yy_value b);

void yy_set_location(const char *file, int line, int column)
{
    yy_file = file ? file : "";
    yy_line = line;
    yy_column = column;
}

void yy_enter_function(const char *name)
{
    if (yy_call_depth < YY_CALL_STACK_MAX)
    {
        yy_call_frame *frame = &yy_call_stack[yy_call_depth++];
        frame->name = name ? name : "";
        frame->file = yy_file;
        frame->line = yy_line;
        frame->column = yy_column;
    }
    else
    {
        yy_call_overflow++;
    }
}

void yy_leave_function(void)
{
    if (yy_call_overflow > 0)
    {
        yy_call_overflow--;
        return;
    }
    if (yy_call_depth > 0)
    {
        yy_call_frame *frame = &yy_call_stack[--yy_call_depth];
        yy_file = frame->file;
        yy_line = frame->line;
        yy_column = frame->column;
    }
}

static void yy_print_call_stack(void)
{
    int i;
    if (yy_call_depth == 0 && yy_call_overflow == 0)
        return;
    fputs("调用栈：\n", stderr);
    if (yy_call_overflow > 0)
        fputs("  …（调用层数过深，已省略）\n", stderr);
    for (i = yy_call_depth - 1; i >= 0; i--)
        fprintf(stderr, "  在 %s 中\n", yy_call_stack[i].name);
}

static void yy_print_error_prefix(const char *code)
{
    if (yy_file[0] != '\0' && yy_line > 0)
        fprintf(stderr, "运行错误[%s]（%s：第 %d 行第 %d 列）：",
            code, yy_file, yy_line, yy_column);
    else if (yy_file[0] != '\0')
        fprintf(stderr, "运行错误[%s]（%s）：", code, yy_file);
    else if (yy_line > 0)
        fprintf(stderr, "运行错误[%s]（第 %d 行第 %d 列）：", code, yy_line, yy_column);
    else
        fprintf(stderr, "运行错误[%s]：", code);
}

static void yy_alloc_fail(void)
{
    fflush(stdout);
    yy_print_error_prefix("R9001");
    fputs("内存不足。\n", stderr);
    yy_print_call_stack();
    exit(3);
}

static void *yy_alloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p)
        yy_alloc_fail();
    return p;
}

static void yy_error_code(const char *code, const char *fmt, ...)
{
    va_list ap;
    fflush(stdout);
    yy_print_error_prefix(code);
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    yy_print_call_stack();
    exit(2);
}

#define yy_error(...) yy_error_code("R0001", __VA_ARGS__)
#define yy_error_type(...) yy_error_code("R1001", __VA_ARGS__)
#define yy_error_math(...) yy_error_code("R2001", __VA_ARGS__)
#define yy_error_index(...) yy_error_code("R3001", __VA_ARGS__)
#define yy_error_assert(...) yy_error_code("R4001", __VA_ARGS__)
#define yy_error_call(...) yy_error_code("R5001", __VA_ARGS__)
#define yy_error_resource(...) yy_error_code("R9001", __VA_ARGS__)

static const char *yy_type_name(const yy_value *v)
{
    switch (v->kind)
    {
        case YY_KONG: return "空";
        case YY_SHU: return "数";
        case YY_ZHENG: return "整数";
        case YY_ZIJIE: return "字节";
        case YY_WEN: return "文";
        case YY_ZHENWEI: return "真伪";
        case YY_MEI: return v->enum_name && v->enum_name[0] ? v->enum_name : "枚举";
        case YY_BIAO:
            if (v->array && v->array->is_map && v->array->record_name &&
                v->array->record_name[0])
                return v->array->record_name;
            if (v->array && v->array->record_name && v->array->record_name[0])
                return v->array->record_name;
            if (v->array && v->array->is_map)
                return "映射";
            return "表";
        default: return "未知";
    }
}

static const char *yy_text_data(yy_value v)
{
    if (v.kind == YY_WEN && v.text)
        return v.text;
    return "";
}

yy_value yy_nil(void)
{
    yy_value v;
    memset(&v, 0, sizeof v);
    v.kind = YY_KONG;
    return v;
}

yy_value yy_num(double n)
{
    yy_value v = yy_nil();
    v.kind = YY_SHU;
    v.num = n;
    return v;
}

/* 整数按三十二位二补码保存。无符号值的低 32 位转换为有符号值，
 * 避免依赖实现定义的高位转换。 */
static int32_t yy_i32_from_u32(uint32_t u)
{
    if (u <= 2147483647u)
        return (int32_t)u;
    return (int32_t)((int64_t)u - 4294967296LL);
}

static int32_t yy_i32_from_i64(int64_t v)
{
    return yy_i32_from_u32((uint32_t)((uint64_t)v & 0xFFFFFFFFu));
}

static uint32_t yy_u32_from_i32(int32_t v)
{
    return (uint32_t)v;
}

static int yy_is_int_kind(int kind)
{
    return kind == YY_ZHENG || kind == YY_ZIJIE;
}

static int yy_is_num_kind(int kind)
{
    return kind == YY_SHU || yy_is_int_kind(kind);
}

static double yy_num_as_double(yy_value v)
{
    return v.kind == YY_SHU ? v.num : (double)v.integer;
}

/* 仅在 yy_need_int 通过后调用。整数与字节的值都保存在 integer 字段。 */
static int32_t yy_int_value(yy_value v)
{
    return v.integer;
}

/* 数上下文把整数与字节转换为浮点数；其他种类保持原样，交由后续运算检查。 */
yy_value yy_num_value(yy_value v)
{
    if (v.kind == YY_ZHENG || v.kind == YY_ZIJIE)
        return yy_num((double)v.integer);
    return v;
}

yy_value yy_int(int32_t n)
{
    yy_value v = yy_nil();
    v.kind = YY_ZHENG;
    v.integer = n;
    return v;
}

yy_value yy_byte(int n)
{
    yy_value v = yy_nil();
    if (n < 0 || n > 255)
        yy_error_type("字节必须在 0 到 255 之间，却得到 %d。", n);
    v.kind = YY_ZIJIE;
    v.integer = (int32_t)n;
    return v;
}

yy_value yy_text_static(const char *s)
{
    yy_value v = yy_nil();
    v.kind = YY_WEN;
    v.text = s ? s : "";
    v.owner = NULL;
    return v;
}

static yy_value yy_text_new(size_t n)
{
    yy_string *p = yy_alloc(sizeof *p + n + 1);
    yy_value v = yy_nil();
    p->h.rc = 1;
    p->h.kind = YY_WEN;
    p->h.gc_internal = 0;
    p->h.gc_gen = 0;
    p->h.prev_all = NULL;
    p->h.next_all = NULL;
    p->cap = n;
    p->len = n;
    v.kind = YY_WEN;
    v.text = p->data;
    v.owner = &p->h;
    yy_live_strings++;
    return v;
}

yy_value yy_text(const char *s)
{
    size_t n = s ? strlen(s) : 0;
    yy_value v = yy_text_new(n);
    yy_string *p = (yy_string *)v.owner;
    memcpy(p->data, s ? s : "", n);
    p->data[n] = '\0';
    return v;
}

yy_value yy_bool(int b)
{
    yy_value v = yy_nil();
    v.kind = YY_ZHENWEI;
    v.boolean = b ? 1 : 0;
    return v;
}

yy_value yy_enum_value(const char *enum_name, const char *enum_case, int order)
{
    yy_value v = yy_nil();
    v.kind = YY_MEI;
    v.enum_name = enum_name ? enum_name : "";
    v.enum_case = enum_case ? enum_case : "";
    v.enum_order = order;
    return v;
}

static yy_value yy_retain(yy_value v)
{
    if (v.owner)
    {
        v.owner->rc++;
        yy_root_sync(v.owner);
    }
    return v;
}

/* 表项引用同时登记内部边，收集器据此区分外部根与表内引用。 */
static void yy_slot_retain(yy_value v)
{
    yy_retain(v);
    if (v.kind == YY_BIAO && v.owner)
    {
        v.owner->gc_internal++;
        yy_root_sync(v.owner);
    }
}

static void yy_slot_release(yy_value v)
{
    if (v.kind == YY_BIAO && v.owner && v.owner->gc_internal > 0)
    {
        v.owner->gc_internal--;
        yy_root_sync(v.owner);
    }
    yy_release(v);
}

/* 持有子值、登记在收集链上的堆类型。新增容器类型时在这里登记，并在遍历中给出子值。 */
static int yy_traceable(int kind)
{
    return kind == YY_BIAO;
}

/* 根表用连续数组保存，对象内记下标，移出时与末项交换，增删都是常数时间。
 * 判定条件是外部引用数大于零，即引用计数减去表内边数。 */
static void yy_root_add(yy_obj *o)
{
    if (yy_root_count == yy_root_cap)
    {
        size_t next = yy_root_cap ? yy_root_cap * 2 : 64;
        yy_obj **grown = realloc(yy_roots, sizeof(*grown) * next);
        if (!grown)
            yy_alloc_fail();
        yy_roots = grown;
        yy_root_cap = next;
    }
    o->root_index = (int)yy_root_count;
    yy_roots[yy_root_count++] = o;
}

static void yy_root_remove(yy_obj *o)
{
    int 位 = o->root_index;
    yy_obj *末尾;
    if (位 < 0)
        return;
    yy_root_count--;
    末尾 = yy_roots[yy_root_count];
    yy_roots[位] = 末尾;
    末尾->root_index = 位;
    o->root_index = -1;
}

/* 引用计数与内部边数每次变化后调用，保证根表始终等于外部引用为正的对象集合。 */
static void yy_root_sync(yy_obj *o)
{
    int 是根;
    if (!yy_traceable(o->kind))
        return;
    是根 = o->rc > o->gc_internal;
    if (是根 && o->root_index < 0)
        yy_root_add(o);
    else if (!是根 && o->root_index >= 0)
        yy_root_remove(o);
}

static void yy_gc_register(yy_obj *o)
{
    o->prev_all = NULL;
    o->next_all = yy_gc_objects;
    if (yy_gc_objects)
        yy_gc_objects->prev_all = o;
    yy_gc_objects = o;
    yy_gc_object_count++;
}

static void yy_gc_unregister(yy_obj *o)
{
    yy_root_remove(o);
    if (o->prev_all)
        o->prev_all->next_all = o->next_all;
    else
        yy_gc_objects = o->next_all;
    if (o->next_all)
        o->next_all->prev_all = o->prev_all;
    o->prev_all = NULL;
    o->next_all = NULL;
    yy_gc_object_count--;
}

typedef void (*yy_child_fn)(yy_value child, void *context);

/* 子值遍历：标记与清扫都从这里取得对象的子值，新增堆类型只需扩展这一处。 */
static void yy_trace_children(yy_obj *o, yy_child_fn visit, void *context)
{
    yy_array *a;
    int i;
    if (!o)
        return;
    if (o->kind == YY_BIAO)
    {
        a = (yy_array *)o;
        for (i = 0; i < a->len; i++)
            visit(a->items[i], context);
    }
}

/* 释放对象本体，子值由调用方按各自语义处理。 */
static void yy_free_object(yy_obj *o)
{
    if (o->kind == YY_WEN)
    {
        yy_live_strings--;
        free(o);
        return;
    }
    if (o->kind == YY_BIAO)
    {
        yy_array *a = (yy_array *)o;
        free(a->map_slots);
        free(a->items);
        free(a);
        return;
    }
    fprintf(stderr, "内部错误：未知的堆对象种类 %d。\n", o->kind);
    abort();
}

static void yy_release_child(yy_value child, void *context)
{
    (void)context;
    yy_slot_release(child);
}

/* 按需增长的对象栈，供标记与销毁使用，避免深链递归消耗调用栈。 */
static void yy_obj_stack_push(yy_obj ***stack, size_t *len, size_t *cap, yy_obj *o)
{
    if (*len == *cap)
    {
        size_t next = *cap ? *cap * 2 : 64;
        yy_obj **grown = realloc(*stack, sizeof(*grown) * next);
        if (!grown)
            yy_alloc_fail();
        *stack = grown;
        *cap = next;
    }
    (*stack)[(*len)++] = o;
}

/* 对象栈只在深层结构时增长，用完必为空；容量超过保留上限就整块释放，
 * 避免一次深结构让进程长期占住大块内存。 */
static void yy_obj_stack_release(yy_obj ***stack, size_t *len, size_t *cap)
{
    if (*cap <= YY_OBJ_STACK_KEEP)
        return;
    free(*stack);
    *stack = NULL;
    *len = 0;
    *cap = 0;
}

/* 释放沿无环链递归下降时，调用栈深度随链长增长。待释放对象先进栈，
 * 由最外层调用逐个出栈处理，链再深也只占常数调用栈。 */
static void yy_destroy(yy_obj *o)
{
    if (!o)
        return;
    if (!yy_traceable(o->kind))
    {
        yy_free_object(o);
        return;
    }
    yy_obj_stack_push(&yy_destroy_stack, &yy_destroy_len, &yy_destroy_cap, o);
    if (yy_destroying)
        return;
    yy_destroying = 1;
    yy_gc_pause++;
    while (yy_destroy_len > 0)
    {
        yy_obj *cur = yy_destroy_stack[--yy_destroy_len];
        yy_gc_unregister(cur);
        yy_trace_children(cur, yy_release_child, NULL);
        yy_free_object(cur);
    }
    yy_gc_pause--;
    yy_destroying = 0;
    yy_obj_stack_release(&yy_destroy_stack, &yy_destroy_len, &yy_destroy_cap);
}

/* 收集成本随存活对象数增长；提示阈值同步放大，保持均摊成本稳定。 */
static size_t yy_gc_hint_limit(void)
{
    size_t limit = yy_gc_object_count > 0 ? (size_t)yy_gc_object_count / 8 : 0;
    return limit > 8 ? limit : 8;
}

static void yy_release(yy_value v)
{
    yy_obj *o = v.owner;
    if (!o)
        return;
    if (o->rc > 1)
    {
        o->rc--;
        yy_root_sync(o);
        if (yy_traceable(o->kind) && !yy_collecting && yy_gc_pause == 0)
        {
            yy_cycle_hints++;
            if (yy_cycle_hints >= yy_gc_hint_limit())
            {
                yy_cycle_hints = 0;
                yy_collect_cycles();
            }
        }
        return;
    }
    o->rc = 0;
    yy_root_sync(o);
    yy_destroy(o);
}

void yy_assign(yy_value *slot, yy_value value)
{
    yy_retain(value);
    yy_release(*slot);
    *slot = value;
}

void yy_increment(yy_value *slot)
{
    if (slot->kind == YY_ZHENG)
    {
        yy_assign(slot, yy_int(yy_i32_from_i64((int64_t)slot->integer + 1)));
        return;
    }
    if (slot->kind == YY_ZIJIE)
    {
        int 下一 = (int)slot->integer + 1;
        yy_assign(slot, yy_byte(下一 > 255 ? 0 : 下一));
        return;
    }
    yy_value n = yy_add(*slot, yy_num(1.0));
    yy_assign(slot, n);
    yy_release(n);
}

size_t yy_scope_mark(void)
{
    return yy_scope_count;
}

void yy_scope_bind(yy_value *slot)
{
    if (yy_scope_count == yy_scope_cap)
    {
        yy_scope_cap = yy_scope_cap ? yy_scope_cap * 2 : 64;
        yy_scope_slots = realloc(yy_scope_slots, sizeof(*yy_scope_slots) * yy_scope_cap);
        if (!yy_scope_slots)
            yy_alloc_fail();
    }
    yy_scope_slots[yy_scope_count++] = slot;
}

void yy_scope_release(size_t mark)
{
    while (yy_scope_count > mark)
    {
        yy_value *slot = yy_scope_slots[--yy_scope_count];
        if (!slot)
            continue;
        yy_release(*slot);
        *slot = yy_nil();
    }
}

void yy_register_global(yy_value *slot)
{
    if (yy_global_count == yy_global_cap)
    {
        yy_global_cap = yy_global_cap ? yy_global_cap * 2 : 16;
        yy_globals = realloc(yy_globals, sizeof(*yy_globals) * yy_global_cap);
        if (!yy_globals)
            yy_alloc_fail();
    }
    yy_globals[yy_global_count++] = slot;
}

static void yy_mark_push(yy_obj *o)
{
    o->gc_gen = yy_gc_generation;
    yy_obj_stack_push(&yy_mark_stack, &yy_mark_len, &yy_mark_cap, o);
}

static void yy_mark_root(yy_obj *o)
{
    if (!o || o->gc_gen == yy_gc_generation)
        return;
    yy_mark_push(o);
}

static void yy_mark_child(yy_value child, void *context)
{
    yy_obj *o;
    (void)context;
    if (child.kind != YY_BIAO || !child.owner)
        return;
    o = child.owner;
    if (o->gc_gen == yy_gc_generation)
        return;
    yy_mark_push(o);
}

/* 标记把待访问对象压入对象栈按层展开，环再深也不消耗调用栈。 */
static void yy_mark_drain(void)
{
    while (yy_mark_len > 0)
    {
        yy_obj *o = yy_mark_stack[--yy_mark_len];
        yy_trace_children(o, yy_mark_child, NULL);
    }
    yy_obj_stack_release(&yy_mark_stack, &yy_mark_len, &yy_mark_cap);
}

static void yy_sweep_child(yy_value child, void *context)
{
    yy_obj *target;
    (void)context;
    if (child.kind != YY_BIAO || !child.owner)
    {
        yy_release(child);
        return;
    }
    target = child.owner;
    if (target->gc_gen != yy_gc_generation)
        return; /* 目标同样不可达，随自身清扫释放。 */
    if (target->gc_internal > 0)
        target->gc_internal--;
    if (target->rc > 0)
        target->rc--;
    yy_root_sync(target);
}

#ifndef YY_NDEBUG
static void yy_count_edge(yy_value child, void *context)
{
    if (child.kind == YY_BIAO && child.owner)
        (*(long *)context)++;
}

/* 内部引用总数必须等于实际的表项内部边数。登记遗漏会让收集误判根，
 * 标准与调试构建在每次收集前校验并就地终止，发布构建省略这段扫描。 */
static void yy_verify_internal(void)
{
    yy_obj *o;
    long recorded = 0;
    long actual = 0;
    long 根数 = 0;
    size_t i;
    for (o = yy_gc_objects; o; o = o->next_all)
    {
        recorded += o->gc_internal;
        if (o->rc > o->gc_internal)
            根数++;
        if (o->root_index >= 0 &&
            (o->root_index >= (int)yy_root_count || yy_roots[o->root_index] != o))
        {
            fprintf(stderr, "内部错误：根表下标 %d 不指向自身。\n", o->root_index);
            abort();
        }
    }
    if (根数 != (long)yy_root_count)
    {
        fprintf(stderr, "内部错误：根表有 %ld 项，外部引用为正的对象有 %ld 个。\n",
                (long)yy_root_count, 根数);
        abort();
    }
    for (i = 0; i < yy_root_count; i++)
    {
        if (!(yy_roots[i]->rc > yy_roots[i]->gc_internal))
        {
            fprintf(stderr, "内部错误：根表第 %ld 项没有外部引用。\n", (long)i);
            abort();
        }
    }
    for (o = yy_gc_objects; o; o = o->next_all)
        yy_trace_children(o, yy_count_edge, &actual);
    if (recorded != actual)
    {
        fprintf(stderr, "内部错误：内部引用计数为 %ld，实际内部边为 %ld。\n", recorded, actual);
        abort();
    }
}
#endif

/* 收集器用代数标记代替清零：每轮换一个新的标记值，内部边计数在写入时增量维护，
 * 收集只做根标记与清扫。所有堆类型共用同一套子值遍历。 */
static void yy_collect_cycles(void)
{
    yy_obj *o;
    yy_obj *next;
    yy_obj *dead = NULL;
    size_t 根;

    if (yy_collecting || yy_gc_pause != 0 || !yy_gc_objects)
        return;
    yy_collecting = 1;

    yy_gc_generation++;
    if (yy_gc_generation == 0)
    {
        for (o = yy_gc_objects; o; o = o->next_all)
            o->gc_gen = 0;
        yy_gc_generation = 1;
    }
#ifndef YY_NDEBUG
    yy_verify_internal();
#endif
    for (根 = 0; 根 < yy_root_count; 根++)
        yy_mark_root(yy_roots[根]);
    yy_mark_drain();

    /* 清扫分两步：先摘除全部不可达对象并处理指向可达对象的边，再统一释放。
     * 不可达对象之间互相引用，边处理会查看目标对象的代数；
     * 若边处理时顺手释放，后处理的对象就可能读到已经释放的邻居。 */
    o = yy_gc_objects;
    while (o)
    {
        next = o->next_all;
        if (o->gc_gen != yy_gc_generation)
        {
            yy_trace_children(o, yy_sweep_child, NULL);
            yy_gc_unregister(o);
            o->next_all = dead;
            dead = o;
        }
        o = next;
    }
    while (dead)
    {
        yy_obj *freed = dead;
        dead = dead->next_all;
        yy_free_object(freed);
    }

    yy_collecting = 0;
}

typedef struct
{
    char *data;
    size_t len;
    size_t cap;
} yy_buf;

static void yy_buf_put(yy_buf *b, const char *s)
{
    size_t n = s ? strlen(s) : 0;
    if (b->len + n + 1 > b->cap)
    {
        size_t cap = b->cap ? b->cap : 64;
        while (cap < b->len + n + 1)
            cap *= 2;
        b->data = realloc(b->data, cap);
        if (!b->data)
            yy_alloc_fail();
        b->cap = cap;
    }
    memcpy(b->data + b->len, s ? s : "", n);
    b->len += n;
    b->data[b->len] = '\0';
}

static size_t yy_format_num(double n, char *buf, size_t cap)
{
    int 长度;
    if (isfinite(n) && n == floor(n) && fabs(n) < 1e15)
        长度 = snprintf(buf, cap, "%.0f", n);
    else
        长度 = snprintf(buf, cap, "%.15g", n);
    return 长度 > 0 && (size_t)长度 < cap ? (size_t)长度 : 0;
}

static size_t yy_format_int(int n, char *buf, size_t cap)
{
    int 长度 = snprintf(buf, cap, "%d", n);
    return 长度 > 0 && (size_t)长度 < cap ? (size_t)长度 : 0;
}

static yy_value yy_num_text(double n)
{
    char buf[64];
    size_t 长度 = yy_format_num(n, buf, sizeof buf);
    buf[长度] = '\0';
    return yy_text(buf);
}

static int yy_text_depth = 0;
static yy_array *yy_text_stack[64];

static yy_value yy_to_text(yy_value v)
{
    switch (v.kind)
    {
        case YY_KONG:
            return yy_text_static("空");
        case YY_SHU:
            return yy_num_text(v.num);
        case YY_ZHENG:
        case YY_ZIJIE:
        {
            char buf[32];
            size_t 长度 = yy_format_int((int)v.integer, buf, sizeof buf);
            buf[长度] = '\0';
            return yy_text(buf);
        }
        case YY_WEN:
            return yy_retain(v);
        case YY_ZHENWEI:
            return yy_text_static(v.boolean ? "真" : "假");
        case YY_MEI:
        {
            yy_buf 文本 = {0};
            yy_value 结果;
            yy_buf_put(&文本, v.enum_name && v.enum_name[0] ? v.enum_name : "枚举");
            yy_buf_put(&文本, "：");
            yy_buf_put(&文本, v.enum_case ? v.enum_case : "");
            结果 = yy_text(文本.data);
            free(文本.data);
            return 结果;
        }
        case YY_BIAO:
        {
            yy_buf b = {0};
            int i;
            for (i = 0; i < yy_text_depth; i++)
            {
                if (yy_text_stack[i] == v.array)
                    yy_error_resource("表含有循环引用，无法转为文本。");
            }
            if (yy_text_depth >= 64)
                yy_error_resource("表的嵌套过深。");
            yy_text_stack[yy_text_depth++] = v.array;
            if (v.array->is_map)
            {
                yy_buf_put(&b, v.array->record_name && v.array->record_name[0]
                    ? v.array->record_name : "映射");
                yy_buf_put(&b, "：{");
                for (i = 0; i + 1 < v.array->len; i += 2)
                {
                    yy_value 键;
                    yy_value 值;
                    if (i)
                        yy_buf_put(&b, "、");
                    键 = yy_to_text(v.array->items[i]);
                    yy_buf_put(&b, yy_text_data(键));
                    yy_release(键);
                    yy_buf_put(&b, "：");
                    值 = yy_to_text(v.array->items[i + 1]);
                    yy_buf_put(&b, yy_text_data(值));
                    yy_release(值);
                }
                yy_buf_put(&b, "}");
            }
            else
            {
                if (v.array->record_name && v.array->record_name[0])
                {
                    yy_buf_put(&b, v.array->record_name);
                    yy_buf_put(&b, "：");
                }
                else
                    yy_buf_put(&b, "表：");
                for (i = 0; i < v.array->len; i++)
                {
                    yy_value item;
                    if (i)
                        yy_buf_put(&b, "、");
                    item = yy_to_text(v.array->items[i]);
                    yy_buf_put(&b, yy_text_data(item));
                    yy_release(item);
                }
            }
            v = yy_text(b.data);
            free(b.data);
            yy_text_depth--;
            return v;
        }
        default:
            return yy_text_static("未知");
    }
}

yy_value yy_text_of(yy_value v)
{
    return yy_to_text(v);
}

/* 动态字符串保存长度；静态字面量没有对象头，仍需扫描。 */
static size_t yy_text_len(yy_value v)
{
    if (v.owner && v.owner->kind == YY_WEN)
        return ((yy_string *)v.owner)->len;
    return strlen(yy_text_data(v));
}

static yy_value yy_text_concat(yy_value a, yy_value b)
{
    const char *左 = yy_text_data(a);
    const char *右 = yy_text_data(b);
    size_t 左长 = yy_text_len(a);
    size_t 右长 = yy_text_len(b);
    yy_value v;
    yy_string *p;
    if (左长 > (size_t)-1 - 右长 - 1)
        yy_alloc_fail();
    v = yy_text_new(左长 + 右长);
    p = (yy_string *)v.owner;
    memcpy(p->data, 左, 左长);
    memcpy(p->data + 左长, 右, 右长);
    p->data[左长 + 右长] = '\0';
    return v;
}

/* 自赋值累加：目标字符串独占时原地追加，避免每轮复制整个前缀。 */
static yy_string *yy_text_reserve(yy_value *slot, size_t 需要)
{
    yy_string *p = (yy_string *)slot->owner;
    if (p->cap < 需要)
    {
        size_t cap = p->cap ? p->cap : 16;
        while (cap < 需要)
        {
            if (cap > (size_t)-1 / 2)
                yy_alloc_fail();
            cap *= 2;
        }
        p = realloc(p, sizeof *p + cap + 1);
        if (!p)
            yy_alloc_fail();
        p->cap = cap;
        slot->owner = &p->h;
    }
    return p;
}

static void yy_text_append_bytes(yy_value *slot, const char *右, size_t 右长, int 自身)
{
    yy_string *p = (yy_string *)slot->owner;
    size_t 左长 = p->len;
    if (左长 > (size_t)-1 - 右长 - 1)
        yy_alloc_fail();
    p = yy_text_reserve(slot, 左长 + 右长);
    if (自身)
    {
        右 = p->data;
        memmove(p->data + 左长, 右, 左长 + 1);
    }
    else
    {
        memcpy(p->data + 左长, 右, 右长 + 1);
    }
    p->len = 左长 + 右长;
    slot->text = p->data;
}

static void yy_text_append(yy_value *slot, yy_value rhs)
{
    if (slot->kind == YY_WEN && slot->owner && slot->owner->kind == YY_WEN &&
        slot->owner->rc == 1 &&
        (rhs.kind == YY_WEN || rhs.kind == YY_SHU || rhs.kind == YY_ZHENG ||
         rhs.kind == YY_ZIJIE || rhs.kind == YY_BIAO || rhs.kind == YY_MEI))
    {
        if (rhs.kind == YY_SHU)
        {
            char buf[64];
            size_t 右长 = yy_format_num(rhs.num, buf, sizeof buf);
            yy_text_append_bytes(slot, buf, 右长, 0);
            return;
        }
        if (rhs.kind == YY_ZHENG || rhs.kind == YY_ZIJIE)
        {
            char buf[32];
            size_t 右长 = yy_format_int((int)rhs.integer, buf, sizeof buf);
            yy_text_append_bytes(slot, buf, 右长, 0);
            return;
        }

        {
            yy_value 文本 = rhs;
            int 转换 = rhs.kind != YY_WEN;
            const char *右;
            size_t 右长;
            int 自身;
            if (转换)
                文本 = yy_to_text(rhs);
            右 = yy_text_data(文本);
            右长 = yy_text_len(文本);
            自身 = 文本.owner == slot->owner;
            if (自身)
                右长 = ((yy_string *)slot->owner)->len;
            yy_text_append_bytes(slot, 右, 右长, 自身);
            if (转换)
                yy_release(文本);
            return;
        }
    }

    {
        yy_value 结果 = yy_add(*slot, rhs);
        yy_assign(slot, 结果);
        yy_release(结果);
    }
}

/* 显式文本转换追加：右值按“文本”函数的结果处理。 */
static void yy_text_append_text(yy_value *slot, yy_value rhs)
{
    if (slot->kind == YY_WEN && slot->owner && slot->owner->kind == YY_WEN &&
        slot->owner->rc == 1)
    {
        if (rhs.kind == YY_SHU)
        {
            char buf[64];
            size_t 右长 = yy_format_num(rhs.num, buf, sizeof buf);
            yy_text_append_bytes(slot, buf, 右长, 0);
            return;
        }
        if (rhs.kind == YY_ZHENG || rhs.kind == YY_ZIJIE)
        {
            char buf[32];
            size_t 右长 = yy_format_int((int)rhs.integer, buf, sizeof buf);
            yy_text_append_bytes(slot, buf, 右长, 0);
            return;
        }
        if (rhs.kind == YY_WEN)
        {
            const char *右 = yy_text_data(rhs);
            size_t 右长 = yy_text_len(rhs);
            int 自身 = rhs.owner == slot->owner;
            if (自身)
                右长 = ((yy_string *)slot->owner)->len;
            yy_text_append_bytes(slot, 右, 右长, 自身);
            return;
        }

        {
            yy_value 文本 = yy_to_text(rhs);
            const char *右 = yy_text_data(文本);
            size_t 右长 = yy_text_len(文本);
            yy_text_append_bytes(slot, 右, 右长, 0);
            yy_release(文本);
            return;
        }
    }

    {
        yy_value 文本 = yy_to_text(rhs);
        yy_value 结果 = yy_add(*slot, 文本);
        yy_assign(slot, 结果);
        yy_release(结果);
        yy_release(文本);
    }
}

void yy_print_value(yy_value v)
{
    yy_value text = yy_to_text(v);
    fputs(yy_text_data(text), stdout);
    yy_release(text);
}

void yy_print_newline(void)
{
    fputc('\n', stdout);
}

int yy_truth(yy_value v)
{
    switch (v.kind)
    {
        case YY_KONG: return 0;
        case YY_SHU: return v.num != 0.0;
        case YY_ZHENG:
        case YY_ZIJIE: return v.integer != 0;
        case YY_WEN: return yy_text_data(v)[0] != '\0';
        case YY_ZHENWEI: return v.boolean;
        case YY_MEI: return 1;
        case YY_BIAO: return v.array->len > 0;
        default: return 0;
    }
}

static void yy_need_num(const char *op, yy_value v)
{
    if (!yy_is_num_kind(v.kind))
        yy_error_type("“%s”需要数、整数或字节，却得到“%s”。", op, yy_type_name(&v));
}

static void yy_need_int(const char *op, yy_value v)
{
    if (!yy_is_int_kind(v.kind))
        yy_error_type("“%s”需要整数或字节，却得到“%s”。", op, yy_type_name(&v));
}

yy_value yy_add(yy_value a, yy_value b)
{
    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
    {
        if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
            return yy_int(yy_i32_from_i64((int64_t)a.integer + b.integer));
        return yy_num(yy_num_as_double(a) + yy_num_as_double(b));
    }
    if (a.kind == YY_WEN || b.kind == YY_WEN || a.kind == YY_BIAO || b.kind == YY_BIAO ||
        a.kind == YY_MEI || b.kind == YY_MEI)
    {
        yy_value ta = yy_to_text(a);
        yy_value tb = yy_to_text(b);
        yy_value r = yy_text_concat(ta, tb);
        yy_release(ta);
        yy_release(tb);
        return r;
    }
    yy_error_type("“%s”与“%s”不能相加。", yy_type_name(&a), yy_type_name(&b));
    return yy_nil();
}

yy_value yy_sub(yy_value a, yy_value b)
{
    yy_need_num("减", a);
    yy_need_num("减", b);
    if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
        return yy_int(yy_i32_from_i64((int64_t)a.integer - b.integer));
    return yy_num(yy_num_as_double(a) - yy_num_as_double(b));
}

yy_value yy_mul(yy_value a, yy_value b)
{
    yy_need_num("乘", a);
    yy_need_num("乘", b);
    if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
        return yy_int(yy_i32_from_i64((int64_t)a.integer * b.integer));
    return yy_num(yy_num_as_double(a) * yy_num_as_double(b));
}

yy_value yy_div(yy_value a, yy_value b)
{
    yy_need_num("除", a);
    yy_need_num("除", b);
    if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
    {
        if (b.integer == 0)
            yy_error_math("除数不能为零。");
        if (a.integer == INT32_MIN && b.integer == -1)
            yy_error_math("整数除法溢出。");
        return yy_int(a.integer / b.integer);
    }
    if (yy_num_as_double(b) == 0.0)
        yy_error_math("除数不能为零。");
    return yy_num(yy_num_as_double(a) / yy_num_as_double(b));
}

yy_value yy_mod(yy_value a, yy_value b)
{
    yy_need_num("余", a);
    yy_need_num("余", b);
    if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
    {
        if (b.integer == 0)
            yy_error_math("取余的除数不能为零。");
        if (a.integer == INT32_MIN && b.integer == -1)
            return yy_int(0);
        return yy_int(a.integer % b.integer);
    }
    if (yy_num_as_double(b) == 0.0)
        yy_error_math("取余的除数不能为零。");
    return yy_num(fmod(yy_num_as_double(a), yy_num_as_double(b)));
}

yy_value yy_pow(yy_value a, yy_value b)
{
    yy_need_num("幂", a);
    yy_need_num("幂", b);
    return yy_num(pow(yy_num_as_double(a), yy_num_as_double(b)));
}

yy_value yy_neg(yy_value a)
{
    yy_need_num("负", a);
    if (yy_is_int_kind(a.kind))
        return yy_int(yy_i32_from_i64(-(int64_t)a.integer));
    return yy_num(-a.num);
}

yy_value yy_bit_not(yy_value a)
{
    yy_need_int("取反", a);
    return yy_int(yy_i32_from_u32(~yy_u32_from_i32(yy_int_value(a))));
}

yy_value yy_bit_and(yy_value a, yy_value b)
{
    yy_need_int("按位与", a);
    yy_need_int("按位与", b);
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) &
        yy_u32_from_i32(yy_int_value(b))));
}

yy_value yy_bit_or(yy_value a, yy_value b)
{
    yy_need_int("按位或", a);
    yy_need_int("按位或", b);
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) |
        yy_u32_from_i32(yy_int_value(b))));
}

yy_value yy_bit_xor(yy_value a, yy_value b)
{
    yy_need_int("按位异或", a);
    yy_need_int("按位异或", b);
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) ^
        yy_u32_from_i32(yy_int_value(b))));
}

static int yy_shift_count(yy_value b)
{
    yy_need_int("移位", b);
    if (b.integer < 0 || b.integer > 31)
        yy_error_math("移位位数必须在 0 到 31 之间，却得到 %d。", (int)b.integer);
    return (int)b.integer;
}

yy_value yy_shift_left(yy_value a, yy_value b)
{
    int n;
    yy_need_int("左移", a);
    n = yy_shift_count(b);
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) << n));
}

yy_value yy_shift_right(yy_value a, yy_value b)
{
    int n;
    int32_t x;
    uint32_t u;
    yy_need_int("右移", a);
    n = yy_shift_count(b);
    x = yy_int_value(a);
    u = yy_u32_from_i32(x);
    if (x >= 0)
        return yy_int(yy_i32_from_u32(u >> n));
    return yy_int(yy_i32_from_u32(~(~u >> n)));
}

yy_value yy_not(yy_value a)
{
    return yy_bool(!yy_truth(a));
}

static int yy_cmp(yy_value a, yy_value b, int *ok)
{
    *ok = 1;
    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
    {
        if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
        {
            if (a.integer < b.integer) return -1;
            if (a.integer > b.integer) return 1;
            return 0;
        }
        double x = yy_num_as_double(a);
        double y = yy_num_as_double(b);
        if (x < y) return -1;
        if (x > y) return 1;
        return 0;
    }
    if (a.kind == YY_WEN && b.kind == YY_WEN)
    {
        int c = strcmp(yy_text_data(a), yy_text_data(b));
        if (c < 0) return -1;
        if (c > 0) return 1;
        return 0;
    }
    *ok = 0;
    return 0;
}

yy_value yy_eq(yy_value a, yy_value b)
{
    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
    {
        if (yy_is_int_kind(a.kind) && yy_is_int_kind(b.kind))
            return yy_bool(a.integer == b.integer);
        return yy_bool(yy_num_as_double(a) == yy_num_as_double(b));
    }
    if (a.kind != b.kind)
        return yy_bool(0);
    switch (a.kind)
    {
        case YY_KONG: return yy_bool(1);
        case YY_SHU: return yy_bool(a.num == b.num);
        case YY_WEN: return yy_bool(strcmp(yy_text_data(a), yy_text_data(b)) == 0);
        case YY_ZHENWEI: return yy_bool(a.boolean == b.boolean);
        case YY_MEI:
            return yy_bool(strcmp(a.enum_name ? a.enum_name : "",
                b.enum_name ? b.enum_name : "") == 0 &&
                strcmp(a.enum_case ? a.enum_case : "",
                b.enum_case ? b.enum_case : "") == 0);
        case YY_BIAO: return yy_bool(a.array == b.array);
        default: return yy_bool(0);
    }
}

yy_value yy_ne(yy_value a, yy_value b)
{
    yy_value e = yy_eq(a, b);
    return yy_bool(!e.boolean);
}

static void yy_need_order(yy_value a, yy_value b, int ok)
{
    if (!ok)
        yy_error_type("“%s”与“%s”不能比较大小。", yy_type_name(&a), yy_type_name(&b));
}

yy_value yy_lt(yy_value a, yy_value b)
{
    int ok;
    int c = yy_cmp(a, b, &ok);
    yy_need_order(a, b, ok);
    return yy_bool(c < 0);
}

yy_value yy_le(yy_value a, yy_value b)
{
    int ok;
    int c = yy_cmp(a, b, &ok);
    yy_need_order(a, b, ok);
    return yy_bool(c <= 0);
}

yy_value yy_gt(yy_value a, yy_value b)
{
    int ok;
    int c = yy_cmp(a, b, &ok);
    yy_need_order(a, b, ok);
    return yy_bool(c > 0);
}

yy_value yy_ge(yy_value a, yy_value b)
{
    int ok;
    int c = yy_cmp(a, b, &ok);
    yy_need_order(a, b, ok);
    return yy_bool(c >= 0);
}

yy_value yy_arr_new(void)
{
    yy_value v = yy_nil();
    yy_array *a = yy_alloc(sizeof *a);
    a->h.rc = 1;
    a->h.kind = YY_BIAO;
    a->h.gc_internal = 0;
    a->h.gc_gen = 0;
    a->h.root_index = -1;
    yy_gc_register(&a->h);
    yy_root_sync(&a->h);
    a->len = 0;
    a->cap = 0;
    a->items = NULL;
    a->record_name = NULL;
    a->is_map = 0;
    a->map_slots = NULL;
    a->map_cap = 0;
    v.kind = YY_BIAO;
    v.array = a;
    v.owner = &a->h;
    return v;
}

yy_value yy_arr_new_record(const char *record_name)
{
    yy_value v = yy_arr_new();
    v.array->record_name = record_name;
    return v;
}

yy_value yy_map_new(const char *map_name)
{
    yy_value v = yy_arr_new();
    v.array->record_name = map_name;
    v.array->is_map = 1;
    return v;
}

void yy_arr_push(yy_value arr, yy_value item)
{
    yy_array *a;
    if (arr.kind != YY_BIAO)
        yy_error_type("“追加”需要表，却得到“%s”。", yy_type_name(&arr));
    a = arr.array;
    if (a->len == a->cap)
    {
        a->cap = a->cap ? a->cap * 2 : 8;
        a->items = realloc(a->items, sizeof(yy_value) * a->cap);
        if (!a->items)
            yy_alloc_fail();
    }
    yy_slot_retain(item);
    a->items[a->len++] = item;
}

/* 先替换表项再释放旧值：释放可能触发收集，此时表项必须已经指向新值，
 * 内部边计数与实际边保持一致。 */
static void yy_arr_set(yy_array *a, int i, yy_value item)
{
    yy_value old = a->items[i];
    yy_slot_retain(item);
    a->items[i] = item;
    yy_slot_release(old);
}

static void yy_need_table(yy_value v, const char *op)
{
    if (v.kind != YY_BIAO || v.array->is_map)
        yy_error_type("“%s”需要表，却得到“%s”。", op, yy_type_name(&v));
}

int yy_arr_count(yy_value v)
{
    yy_need_table(v, "遍历");
    return v.array->len;
}

yy_value yy_arr_at_int(yy_value v, int i)
{
    yy_need_table(v, "取项");
    if (i < 0 || i >= v.array->len)
        yy_error_index("第 %d 项超出范围。", i + 1);
    return yy_retain(v.array->items[i]);
}

/* 映射：键值按插入顺序存放在 items 中，map_slots 保存键项下标。
 * 查找走哈希索引，映射键表与值表仍按 items 中的插入顺序生成。 */

static uint64_t yy_hash_text(uint64_t h, const char *s)
{
    while (*s)
    {
        h ^= (unsigned char)*s++;
        h *= 1099511628211ULL;
    }
    return h;
}

static uint64_t yy_hash_double(double d)
{
    uint64_t bits;
    if (d == 0.0)
        d = 0.0;
    memcpy(&bits, &d, sizeof bits);
    bits ^= bits >> 33;
    bits *= 0xff51afd7ed558ccdULL;
    bits ^= bits >> 33;
    return bits;
}

static uint64_t yy_hash_value(yy_value v)
{
    switch (v.kind)
    {
        case YY_KONG:
            return 0x9e3779b97f4a7c15ULL;
        case YY_SHU:
            return yy_hash_double(v.num);
        case YY_ZHENG:
        case YY_ZIJIE:
            return yy_hash_double((double)v.integer);
        case YY_WEN:
            return yy_hash_text(14695981039346656037ULL, yy_text_data(v));
        case YY_ZHENWEI:
            return v.boolean ? 0x6a09e667f3bcc909ULL : 0xbb67ae8584caa73bULL;
        case YY_MEI:
        {
            uint64_t h = yy_hash_text(14695981039346656037ULL,
                v.enum_name ? v.enum_name : "");
            return yy_hash_text(h, v.enum_case ? v.enum_case : "");
        }
        case YY_BIAO:
            return (uint64_t)(uintptr_t)v.array;
        default:
            return (uint64_t)v.kind;
    }
}

static void yy_map_index_insert(yy_array *a, int key_index)
{
    size_t mask = (size_t)a->map_cap - 1;
    size_t pos = (size_t)yy_hash_value(a->items[key_index]) & mask;
    while (a->map_slots[pos] >= 0)
        pos = (pos + 1) & mask;
    a->map_slots[pos] = key_index;
}

static void yy_map_index_rebuild(yy_array *a)
{
    int entries = a->len / 2;
    size_t 需要 = (size_t)entries * 2;
    int cap = 8;
    int i;
    while ((size_t)cap < 需要)
    {
        if (cap > INT_MAX / 2)
            yy_alloc_fail();
        cap *= 2;
    }
    free(a->map_slots);
    a->map_slots = yy_alloc(sizeof(int) * (size_t)cap);
    a->map_cap = cap;
    for (i = 0; i < cap; i++)
        a->map_slots[i] = -1;
    for (i = 0; i + 1 < a->len; i += 2)
        yy_map_index_insert(a, i);
}

static yy_array *yy_map_array(yy_value v, const char *op)
{
    if (v.kind != YY_BIAO || !v.array || !v.array->is_map)
        yy_error_type("“%s”需要映射，却得到“%s”。", op, yy_type_name(&v));
    return v.array;
}

static int yy_map_find(yy_array *a, yy_value key)
{
    size_t mask;
    size_t pos;
    if (!a->map_slots)
        yy_map_index_rebuild(a);
    mask = (size_t)a->map_cap - 1;
    pos = (size_t)yy_hash_value(key) & mask;
    while (a->map_slots[pos] >= 0)
    {
        int i = a->map_slots[pos];
        if (yy_eq(a->items[i], key).boolean)
            return i;
        pos = (pos + 1) & mask;
    }
    return -1;
}

yy_value yy_map_get(yy_value v, yy_value key)
{
    yy_array *a = yy_map_array(v, "取映射");
    int i = yy_map_find(a, key);
    if (i < 0)
    {
        yy_value 文本 = yy_to_text(key);
        yy_error_index("映射“%s”中没有键“%s”。", yy_type_name(&v), yy_text_data(文本));
        yy_release(文本);
        return yy_nil();
    }
    return yy_retain(a->items[i + 1]);
}

void yy_map_set(yy_value v, yy_value key, yy_value value)
{
    yy_array *a = yy_map_array(v, "置映射");
    int i = yy_map_find(a, key);
    if (i >= 0)
    {
        yy_arr_set(a, i + 1, value);
        return;
    }
    yy_arr_push(v, key);
    yy_arr_push(v, value);
    if (a->len > a->map_cap)
        yy_map_index_rebuild(a);
    else
        yy_map_index_insert(a, a->len - 2);
}

yy_value yy_map_has(yy_value v, yy_value key)
{
    yy_array *a = yy_map_array(v, "映射含键");
    return yy_bool(yy_map_find(a, key) >= 0);
}

yy_value yy_map_length(yy_value v)
{
    yy_array *a = yy_map_array(v, "映射长度");
    return yy_num((double)(a->len / 2));
}

yy_value yy_map_keys(yy_value v)
{
    yy_array *a = yy_map_array(v, "映射键");
    yy_value 结果 = yy_arr_new();
    int i;
    for (i = 0; i + 1 < a->len; i += 2)
        yy_arr_push(结果, a->items[i]);
    return 结果;
}

yy_value yy_map_values(yy_value v)
{
    yy_array *a = yy_map_array(v, "映射值");
    yy_value 结果 = yy_arr_new();
    int i;
    for (i = 0; i + 1 < a->len; i += 2)
        yy_arr_push(结果, a->items[i + 1]);
    return 结果;
}

/* 枚举：值按值复制，类型名与案例名指向生成的 C 字符串常量。 */

static void yy_need_enum(yy_value v, const char *op)
{
    if (v.kind != YY_MEI)
        yy_error_type("“%s”需要枚举，却得到“%s”。", op, yy_type_name(&v));
}

yy_value yy_enum_name(yy_value v)
{
    yy_need_enum(v, "枚举名");
    return yy_text_static(v.enum_case ? v.enum_case : "");
}

yy_value yy_enum_order(yy_value v)
{
    yy_need_enum(v, "枚举序");
    return yy_num((double)v.enum_order);
}

/* 内置函数 */

typedef yy_value (*yy_builtin_fn)(yy_value *args, int argc);

typedef struct
{
    const char *name;
    int min;
    int max;
    yy_builtin_fn fn;
} yy_builtin;

static int yy_utf8_len(const char *s)
{
    int n = 0;
    while (*s)
    {
        if (((unsigned char)*s & 0xC0) != 0x80)
            n++;
        s++;
    }
    return n;
}

static void yy_check_arity(const char *fname, int argc, int min, int max)
{
    if (argc < min || argc > max)
    {
        if (min == max)
            yy_error_call("函数“%s”需要 %d 个参数，却得到 %d 个。", fname, min, argc);
        else
            yy_error_call("函数“%s”需要 %d 至 %d 个参数，却得到 %d 个。", fname, min, max, argc);
    }
}

static yy_value yy_b_len(yy_value *a, int n)
{
    yy_check_arity("长度", n, 1, 1);
    if (a[0].kind == YY_WEN)
        return yy_num(yy_utf8_len(yy_text_data(a[0])));
    if (a[0].kind == YY_BIAO)
        return yy_num(a[0].array->len);
    yy_error_type("“长度”需要文或表，却得到“%s”。", yy_type_name(&a[0]));
    return yy_nil();
}

static yy_value yy_b_text(yy_value *a, int n)
{
    yy_check_arity("文本", n, 1, 1);
    return yy_to_text(a[0]);
}

static yy_value yy_b_num(yy_value *a, int n)
{
    char *end;
    double d;
    yy_check_arity("数值", n, 1, 1);
    if (a[0].kind == YY_SHU)
        return a[0];
    if (yy_is_int_kind(a[0].kind))
        return yy_num((double)a[0].integer);
    if (a[0].kind != YY_WEN)
        yy_error_type("“数值”需要文、数、整数或字节，却得到“%s”。", yy_type_name(&a[0]));
    d = strtod(yy_text_data(a[0]), &end);
    while (*end == ' ' || *end == '\t' || *end == '\n' || *end == '\r')
        end++;
    if (end == yy_text_data(a[0]) || *end != '\0')
        yy_error_type("无法把“%s”解释为数。", yy_text_data(a[0]));
    return yy_num(d);
}

static yy_value yy_b_type(yy_value *a, int n)
{
    yy_check_arity("类型", n, 1, 1);
    return yy_text_static(yy_type_name(&a[0]));
}

static yy_value yy_b_integer(yy_value *a, int n)
{
    double d;
    yy_check_arity("整数", n, 1, 1);
    if (a[0].kind == YY_ZHENG)
        return a[0];
    if (a[0].kind == YY_ZIJIE)
        return yy_int(a[0].integer);
    if (a[0].kind != YY_SHU)
        yy_error_type("“整数”需要数、整数或字节，却得到“%s”。", yy_type_name(&a[0]));
    d = a[0].num;
    if (!isfinite(d) || d <= -2147483649.0 || d >= 2147483648.0)
        yy_error_type("数值超出整数范围。");
    return yy_int((int32_t)d);
}

static yy_value yy_b_byte(yy_value *a, int n)
{
    int 值;
    yy_check_arity("字节", n, 1, 1);
    if (a[0].kind == YY_ZIJIE)
        return a[0];
    if (a[0].kind == YY_ZHENG)
        值 = (int)a[0].integer;
    else if (a[0].kind == YY_SHU)
    {
        double d = a[0].num;
        if (!isfinite(d) || d != floor(d))
            yy_error_type("“字节”需要整数值。");
        if (d < 0.0 || d > 255.0)
            yy_error_type("字节必须在 0 到 255 之间，却得到 %.0f。", d);
        值 = (int)d;
    }
    else
    {
        yy_error_type("“字节”需要数、整数或字节，却得到“%s”。", yy_type_name(&a[0]));
        return yy_nil();
    }
    if (值 < 0 || 值 > 255)
        yy_error_type("字节必须在 0 到 255 之间，却得到 %d。", 值);
    return yy_byte(值);
}

static int yy_index_arg(const char *fname, yy_value v)
{
    if (yy_is_int_kind(v.kind))
        return (int)v.integer;
    if (v.kind == YY_SHU)
    {
        double d = v.num;
        if (!isfinite(d) || d != floor(d) || d < (double)INT32_MIN || d > (double)INT32_MAX)
            yy_error_type("“%s”的序号应为整数。", fname);
        return (int)d;
    }
    yy_error_type("“%s”的序号应为数、整数或字节。", fname);
    return 0;
}

static yy_value yy_b_item(yy_value *a, int n)
{
    yy_check_arity("项", n, 2, 2);
    return yy_arr_at_int(a[0], yy_index_arg("项", a[1]) - 1);
}

static yy_value yy_b_setitem(yy_value *a, int n)
{
    int 序号;
    yy_check_arity("置项", n, 3, 3);
    yy_need_table(a[0], "置项");
    序号 = yy_index_arg("置项", a[1]);
    if (序号 < 1 || 序号 > a[0].array->len)
        yy_error_index("第 %d 项超出范围（共 %d 项）。", 序号, a[0].array->len);
    yy_arr_set(a[0].array, 序号 - 1, a[2]);
    return yy_nil();
}

static yy_value yy_b_push(yy_value *a, int n)
{
    yy_check_arity("追加", n, 2, 2);
    yy_need_table(a[0], "追加");
    yy_arr_push(a[0], a[1]);
    return yy_retain(a[0]);
}

static double yy_math_arg(const char *fname, yy_value *a)
{
    if (!yy_is_num_kind(a[0].kind))
        yy_error_type("“%s”需要数、整数或字节，却得到“%s”。", fname, yy_type_name(&a[0]));
    return yy_num_as_double(a[0]);
}

static yy_value yy_b_sqrt(yy_value *a, int n)
{
    double x;
    yy_check_arity("开方", n, 1, 1);
    x = yy_math_arg("开方", a);
    if (x < 0)
        yy_error_math("负数不能开平方。");
    return yy_num(sqrt(x));
}

static yy_value yy_b_abs(yy_value *a, int n)
{
    yy_check_arity("绝对值", n, 1, 1);
    return yy_num(fabs(yy_math_arg("绝对值", a)));
}

static yy_value yy_b_floor(yy_value *a, int n)
{
    yy_check_arity("向下取整", n, 1, 1);
    return yy_num(floor(yy_math_arg("向下取整", a)));
}

static yy_value yy_b_ceil(yy_value *a, int n)
{
    yy_check_arity("向上取整", n, 1, 1);
    return yy_num(ceil(yy_math_arg("向上取整", a)));
}

static yy_value yy_b_round(yy_value *a, int n)
{
    yy_check_arity("四舍五入", n, 1, 1);
    return yy_num(round(yy_math_arg("四舍五入", a)));
}

static yy_value yy_b_sin(yy_value *a, int n)
{
    yy_check_arity("正弦", n, 1, 1);
    return yy_num(sin(yy_math_arg("正弦", a)));
}

static yy_value yy_b_cos(yy_value *a, int n)
{
    yy_check_arity("余弦", n, 1, 1);
    return yy_num(cos(yy_math_arg("余弦", a)));
}

static yy_value yy_b_tan(yy_value *a, int n)
{
    yy_check_arity("正切", n, 1, 1);
    return yy_num(tan(yy_math_arg("正切", a)));
}

static yy_value yy_b_max(yy_value *a, int n)
{
    double x;
    double y;
    yy_check_arity("最大值", n, 2, 2);
    x = yy_math_arg("最大值", a);
    y = yy_math_arg("最大值", a + 1);
    return yy_num(x > y ? x : y);
}

static yy_value yy_b_min(yy_value *a, int n)
{
    double x;
    double y;
    yy_check_arity("最小值", n, 2, 2);
    x = yy_math_arg("最小值", a);
    y = yy_math_arg("最小值", a + 1);
    return yy_num(x < y ? x : y);
}

static yy_value yy_b_input(yy_value *a, int n)
{
    char buf[4096];
    size_t len;
    yy_check_arity("输入", n, 0, 0);
    (void)a;
    if (!fgets(buf, sizeof buf, stdin))
        return yy_text_static("");
    len = strlen(buf);
    while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
        buf[--len] = '\0';
    return yy_text(buf);
}

static yy_value yy_b_random(yy_value *a, int n)
{
    yy_check_arity("随机数", n, 0, 0);
    (void)a;
    return yy_num((double)rand() / ((double)RAND_MAX + 1.0));
}

static yy_value yy_b_assert(yy_value *a, int n)
{
    yy_check_arity("断言", n, 1, 1);
#ifndef YY_NDEBUG
    if (!yy_truth(a[0]))
        yy_error_assert("断言失败。");
#endif
    return yy_nil();
}

static const yy_builtin yy_builtins[] = {
    {"长度", 1, 1, yy_b_len},
    {"文本", 1, 1, yy_b_text},
    {"数值", 1, 1, yy_b_num},
    {"整数", 1, 1, yy_b_integer},
    {"字节", 1, 1, yy_b_byte},
    {"类型", 1, 1, yy_b_type},
    {"项", 2, 2, yy_b_item},
    {"置项", 3, 3, yy_b_setitem},
    {"追加", 2, 2, yy_b_push},
    {"开方", 1, 1, yy_b_sqrt},
    {"绝对值", 1, 1, yy_b_abs},
    {"向下取整", 1, 1, yy_b_floor},
    {"向上取整", 1, 1, yy_b_ceil},
    {"四舍五入", 1, 1, yy_b_round},
    {"正弦", 1, 1, yy_b_sin},
    {"余弦", 1, 1, yy_b_cos},
    {"正切", 1, 1, yy_b_tan},
    {"最大值", 2, 2, yy_b_max},
    {"最小值", 2, 2, yy_b_min},
    {"输入", 0, 0, yy_b_input},
    {"随机数", 0, 0, yy_b_random},
    {"断言", 1, 1, yy_b_assert},
};

yy_value yy_call(const char *name, yy_value *args, int argc)
{
    size_t i;
    for (i = 0; i < sizeof(yy_builtins) / sizeof(yy_builtins[0]); i++)
    {
        if (strcmp(yy_builtins[i].name, name) == 0)
        {
            yy_check_arity(name, argc, yy_builtins[i].min, yy_builtins[i].max);
            return yy_builtins[i].fn(args, argc);
        }
    }
    yy_error_call("没有名为“%s”的函数。", name);
    return yy_nil();
}

void yy_init(void)
{
    if (yy_inited)
        return;
    yy_inited = 1;
#ifdef _WIN32
    SetConsoleOutputCP(65001);
    SetConsoleCP(65001);
#endif
    srand((unsigned)time(NULL));
}

/* 诊断接口：返回当前存活的堆对象数，供运行库测试与调试使用。 */
long yy_memory_live_objects(void)
{
    return yy_gc_object_count;
}

long yy_memory_live_strings(void)
{
    return yy_live_strings;
}

void yy_shutdown(void)
{
    size_t i;
    for (i = 0; i < yy_global_count; i++)
    {
        if (!yy_globals[i])
            continue;
        yy_release(*yy_globals[i]);
        *yy_globals[i] = yy_nil();
    }
    yy_scope_release(0);
    yy_collect_cycles();
    free(yy_scope_slots);
    yy_scope_slots = NULL;
    yy_scope_count = 0;
    yy_scope_cap = 0;
    free(yy_globals);
    yy_globals = NULL;
    yy_global_count = 0;
    yy_global_cap = 0;
    free(yy_mark_stack);
    yy_mark_stack = NULL;
    yy_mark_len = 0;
    yy_mark_cap = 0;
    free(yy_destroy_stack);
    yy_destroy_stack = NULL;
    yy_destroy_len = 0;
    yy_destroy_cap = 0;
}
