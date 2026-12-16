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
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0602
#endif
#include <windows.h>
#elif __STDC_HOSTED__
#include <sys/resource.h>
#endif

/* ===== 平台接口 =====
 * 运行库只通过这一节接触宿主环境：标准输出与诊断、堆分配、进程终止、随机数。
 * 移植到新的运行环境时替换本节实现，并由目标提供 C 标准库；其余代码保持不变。 */
#define YY_PLATFORM_RANDOM_MAX ((unsigned)RAND_MAX)

static void yy_platform_write_stdout(const char *数据, size_t 长度)
{
    (void)fwrite(数据, 1, 长度, stdout);
}

static void yy_platform_write_stderr(const char *数据, size_t 长度)
{
    (void)fwrite(数据, 1, 长度, stderr);
}

static void yy_platform_flush_stdout(void)
{
    fflush(stdout);
}

static void yy_platform_diag_va(const char *格式, va_list 参数)
{
    vfprintf(stderr, 格式, 参数);
}

static void yy_platform_diag(const char *格式, ...)
{
    va_list 参数;
    va_start(参数, 格式);
    yy_platform_diag_va(格式, 参数);
    va_end(参数);
}

static void *yy_platform_alloc(size_t 大小)
{
    return malloc(大小);
}

static void *yy_platform_realloc(void *指针, size_t 大小)
{
    return realloc(指针, 大小);
}

static void yy_platform_free(void *指针)
{
    free(指针);
}

static void yy_platform_exit(int 状态)
{
    exit(状态);
}

static void yy_platform_abort(void)
{
    abort();
}

static void yy_platform_randomize(void)
{
    srand((unsigned)time(NULL));
}

static unsigned yy_platform_random(void)
{
    return (unsigned)rand();
}

static void yy_platform_init(void)
{
#ifdef _WIN32
    SetConsoleOutputCP(65001);
    SetConsoleCP(65001);
#endif
}

/* 当前线程栈的最低可用地址；平台给不出时返回 NULL。栈顶由调用方传入一个
 * 位于主函数附近的地址。 */
static char *yy_platform_stack_bottom(char *栈顶)
{
#ifdef _WIN32
    ULONG_PTR 低 = 0;
    ULONG_PTR 高 = 0;
    GetCurrentThreadStackLimits(&低, &高);
    (void)栈顶;
    return (char *)低;
#elif __STDC_HOSTED__
    struct rlimit 限制;
    if (getrlimit(RLIMIT_STACK, &限制) == 0 && 限制.rlim_cur != RLIM_INFINITY &&
        限制.rlim_cur > 0)
        return 栈顶 - (size_t)限制.rlim_cur;
    return NULL;
#else
    (void)栈顶;
    return NULL;
#endif
}

/* 本节之外不得直接调用 stdout、stderr、malloc、realloc、free、exit、abort、rand、srand、time。 */

/* ===== 命令行参数 =====
 * 主函数把系统传入的参数交给运行库；参数个数与下标都从一算起，程序名不计入。 */
static int yy_argument_count;
static char **yy_arguments;

#ifdef _WIN32
/* 系统的参数表是本地代码页，统一转成 UTF-8，参数在进程存续期间一直保留。 */
static char *yy_argument_utf8(const char *源)
{
    int 宽数 = MultiByteToWideChar(CP_ACP, 0, 源, -1, NULL, 0);
    wchar_t *宽;
    int 字节数;
    char *结果;
    if (宽数 <= 0)
        return (char *)源;
    宽 = (wchar_t *)yy_platform_alloc(sizeof(wchar_t) * (size_t)宽数);
    if (!宽)
        return (char *)源;
    if (MultiByteToWideChar(CP_ACP, 0, 源, -1, 宽, 宽数) <= 0)
    {
        yy_platform_free(宽);
        return (char *)源;
    }
    字节数 = WideCharToMultiByte(CP_UTF8, 0, 宽, -1, NULL, 0, NULL, NULL);
    if (字节数 <= 0)
    {
        yy_platform_free(宽);
        return (char *)源;
    }
    结果 = (char *)yy_platform_alloc((size_t)字节数);
    if (!结果)
    {
        yy_platform_free(宽);
        return (char *)源;
    }
    WideCharToMultiByte(CP_UTF8, 0, 宽, -1, 结果, 字节数, NULL, NULL);
    yy_platform_free(宽);
    return 结果;
}
#endif

void yy_set_arguments(int argc, char **argv)
{
#ifdef _WIN32
    int i;
    char **表;
    if (argc <= 0 || !argv)
    {
        yy_argument_count = 0;
        yy_arguments = argv;
        return;
    }
    表 = (char **)yy_platform_alloc(sizeof(char *) * (size_t)argc);
    if (!表)
    {
        yy_argument_count = argc - 1;
        yy_arguments = argv;
        return;
    }
    for (i = 0; i < argc; ++i)
        表[i] = yy_argument_utf8(argv[i]);
    yy_argument_count = argc - 1;
    yy_arguments = 表;
#else
    yy_argument_count = argc > 0 ? argc - 1 : 0;
    yy_arguments = argv;
#endif
}
/* ===== 栈保护 =====
 * 进入函数时比较栈指针与栈底，余量不足时报告调用栈溢出。
 * 平台给不出栈底时改用编译期预算 YY_STACK_BUDGET_BYTES。
 * 尾调用复用同一个栈帧，不参与这里的增长。 */
#ifndef YY_STACK_MARGIN_BYTES
#define YY_STACK_MARGIN_BYTES 65536
#endif
#ifndef YY_STACK_BUDGET_BYTES
#define YY_STACK_BUDGET_BYTES 0
#endif

static char *yy_stack_limit;

static void yy_stack_overflow(void);

static void yy_stack_probe_init(void)
{
    char 探针;
    char *栈底 = yy_platform_stack_bottom(&探针);
    if (栈底)
        yy_stack_limit = 栈底 + YY_STACK_MARGIN_BYTES;
#if YY_STACK_BUDGET_BYTES > 0
    else
        yy_stack_limit = &探针 - YY_STACK_BUDGET_BYTES;
#endif
}

/* ===== 值模型 ===== */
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
    YY_MEI,
    YY_CHANG,
    YY_DIZHI
};

struct yy_obj
{
    int rc;
    int kind;
    int gc_internal;
    unsigned gc_gen;
    int root_index;
    unsigned char gc_gray;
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
    uint64_t wide;
    const char *text;
    yy_obj *owner;
    int boolean;
    yy_array *array;
    const char *enum_name;
    const char *enum_case;
    int enum_order;
};

/* ===== 运行时状态 ===== */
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

/* 标记栈记录对象与已扫描到的位置，宽表的扫描可以跨片继续。
 * 栈按固定大小的块串联，增长只追加新块，不会整块搬移已有内容。 */
typedef struct
{
    yy_obj *obj;
    int index;
} yy_mark_item;

#define YY_MARK_BLOCK 4096

typedef struct yy_mark_block
{
    struct yy_mark_block *prev;
    size_t used;
    yy_mark_item items[YY_MARK_BLOCK];
} yy_mark_block;

static yy_mark_block *yy_mark_top = NULL;
static size_t yy_mark_len = 0;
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
static int yy_gc_pause = 0;
static size_t yy_cycle_hints = 0;
static unsigned yy_gc_generation = 0;
static int yy_inited = 0;
static long yy_gc_object_count = 0;
static long yy_live_strings = 0;

/* 收集分四个阶段推进，每个阶段都在释放路径上按固定预算切片，
 * 单次进入运行库的工作量与堆大小无关。 */
enum
{
    YY_GC_IDLE = 0,
    YY_GC_ROOT,
    YY_GC_MARK,
    YY_GC_SWEEP,
    YY_GC_FREE
};

#define YY_GC_ROOT_WORK 1024
#define YY_GC_MARK_WORK 4096
#define YY_GC_SWEEP_WORK 1024
#define YY_GC_FREE_WORK 64
#define YY_GC_TRACE_SLICE 256
/* 强制走完一个阶段的预算，取足够大的正数，避免转成有符号数后变成负值。 */
#define YY_GC_DRAIN ((size_t)1 << 40)

static int yy_gc_phase = YY_GC_IDLE;
static size_t yy_root_cursor = 0;
static yy_obj *yy_sweep_cursor = NULL;
static int yy_sweep_index = 0;
static yy_obj *yy_gc_dead = NULL;

/* 根表存放所有带外部引用的堆对象，收集从这张表出发，不再全堆扫描找根。 */
static yy_obj **yy_roots = NULL;
static size_t yy_root_count = 0;
static size_t yy_root_cap = 0;

/* ===== 前向声明 ===== */
static yy_value yy_retain(yy_value v);
static void yy_root_sync(yy_obj *o);
static void yy_mark_push(yy_obj *o);
static void yy_gc_shade(yy_obj *o);
static void yy_gc_step(void);
static void yy_gc_begin(void);
static void yy_release(yy_value v);
static void yy_destroy(yy_obj *o);
static void yy_collect_cycles(void);
static size_t yy_gc_hint_limit(void);
yy_value yy_add(yy_value a, yy_value b);
yy_value yy_join(yy_value a, yy_value b);
void yy_arr_push(yy_value arr, yy_value item);

/* ===== 诊断与调用栈 ===== */
void yy_set_location(const char *file, int line, int column)
{
    yy_file = file ? file : "";
    yy_line = line;
    yy_column = column;
}

void yy_enter_function(const char *name)
{
    char 探针;
    if (yy_stack_limit && &探针 < yy_stack_limit)
        yy_stack_overflow();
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
    yy_platform_diag("%s", "调用栈：\n");
    if (yy_call_overflow > 0)
        yy_platform_diag("%s", "  …（调用层数过深，已省略）\n");
    for (i = yy_call_depth - 1; i >= 0; i--)
        yy_platform_diag("  在 %s 中\n", yy_call_stack[i].name);
}

static void yy_print_error_prefix(const char *code)
{
    if (yy_file[0] != '\0' && yy_line > 0)
        yy_platform_diag("运行错误[%s]（%s：第 %d 行第 %d 列）：",
            code, yy_file, yy_line, yy_column);
    else if (yy_file[0] != '\0')
        yy_platform_diag("运行错误[%s]（%s）：", code, yy_file);
    else if (yy_line > 0)
        yy_platform_diag("运行错误[%s]（第 %d 行第 %d 列）：", code, yy_line, yy_column);
    else
        yy_platform_diag("运行错误[%s]：", code);
}

static void yy_error_code(const char *code, const char *fmt, ...)
{
    va_list ap;
    yy_platform_flush_stdout();
    yy_print_error_prefix(code);
    va_start(ap, fmt);
    yy_platform_diag_va(fmt, ap);
    va_end(ap);
    yy_platform_write_stderr("\n", 1);
    yy_print_call_stack();
    yy_platform_exit(2);
}

#define yy_error(...) yy_error_code("R0001", __VA_ARGS__)
#define yy_error_type(...) yy_error_code("R1001", __VA_ARGS__)
#define yy_error_math(...) yy_error_code("R2001", __VA_ARGS__)
#define yy_error_index(...) yy_error_code("R3001", __VA_ARGS__)
#define yy_error_assert(...) yy_error_code("R4001", __VA_ARGS__)
#define yy_error_call(...) yy_error_code("R5001", __VA_ARGS__)
#define yy_error_resource(...) yy_error_code("R9001", __VA_ARGS__)

static void yy_alloc_fail(void)
{
    yy_platform_flush_stdout();
    yy_print_error_prefix("R9001");
    yy_platform_diag("%s", "内存不足。\n");
    yy_print_call_stack();
    yy_platform_exit(3);
}
static void yy_stack_overflow(void)
{
    yy_platform_flush_stdout();
    yy_print_error_prefix("R9001");
    yy_platform_diag("%s", "调用栈溢出。\n");
    yy_print_call_stack();
    yy_platform_exit(3);
}

/* ===== 对象内存池 =====
 * 不超过四 KiB 的分配按十六字节分级，从整块区里切分，释放只把块挂回本级空闲链，
 * 不调用系统堆；更大的块走系统堆，释放后缓存复用。收集器的释放段因此不会触发系统堆归还页面的长尾停顿。
 * 空闲链节点存放在块载荷首部，块头记录级别与容量。 */
#define YY_POOL_UNIT 16
#define YY_POOL_MAX 4096
#define YY_POOL_CLASSES (YY_POOL_MAX / YY_POOL_UNIT)
#define YY_POOL_CHUNK (256 * 1024)
#define YY_POOL_LARGE_CACHE (256 * 1024 * 1024)
#define YY_POOL_LARGE ((size_t)-1)

typedef struct
{
    size_t 类;
    size_t 容量;
} yy_block_header;

typedef struct yy_pool_chunk
{
    struct yy_pool_chunk *next;
    char *mem;
} yy_pool_chunk;

static void *yy_pool_free_list[YY_POOL_CLASSES];
static char *yy_pool_cursor[YY_POOL_CLASSES];
static char *yy_pool_end[YY_POOL_CLASSES];
static void *yy_pool_large = NULL;
static size_t yy_pool_large_bytes = 0;
static yy_pool_chunk *yy_pool_chunks = NULL;

static char *yy_pool_chunk_new(void)
{
    yy_pool_chunk *节点 = yy_platform_alloc(sizeof *节点);
    char *mem = yy_platform_alloc(YY_POOL_CHUNK);
    if (!节点 || !mem)
        yy_alloc_fail();
    节点->mem = mem;
    节点->next = yy_pool_chunks;
    yy_pool_chunks = 节点;
    return mem;
}

static void *yy_pool_cut(size_t 类)
{
    size_t 块 = YY_POOL_UNIT + (类 + 1) * YY_POOL_UNIT;
    char *p;
    if (!yy_pool_cursor[类] || (size_t)(yy_pool_end[类] - yy_pool_cursor[类]) < 块)
    {
        char *mem = yy_pool_chunk_new();
        yy_pool_cursor[类] = mem;
        yy_pool_end[类] = mem + YY_POOL_CHUNK;
    }
    p = yy_pool_cursor[类];
    yy_pool_cursor[类] = p + 块;
    ((yy_block_header *)p)->类 = 类;
    ((yy_block_header *)p)->容量 = (类 + 1) * YY_POOL_UNIT;
    return p + YY_POOL_UNIT;
}

static void *yy_alloc(size_t n)
{
#ifdef __SANITIZE_ADDRESS__
    void *p = yy_platform_alloc(n ? n : 1);
    if (!p)
        yy_alloc_fail();
    return p;
#else
    if (n == 0)
        n = 1;
    if (n <= YY_POOL_MAX)
    {
        size_t 类 = (n + YY_POOL_UNIT - 1) / YY_POOL_UNIT - 1;
        void *p = yy_pool_free_list[类];
        if (p)
        {
            yy_pool_free_list[类] = *(void **)p;
            return p;
        }
        return yy_pool_cut(类);
    }
    else
    {
        void **链 = &yy_pool_large;
        while (*链)
        {
            yy_block_header *头 = (yy_block_header *)((char *)*链 - YY_POOL_UNIT);
            if (头->容量 >= n)
            {
                void *p = *链;
                *链 = *(void **)p;
                yy_pool_large_bytes -= 头->容量;
                return p;
            }
            链 = (void **)*链;
        }
        {
            yy_block_header *头 = yy_platform_alloc(YY_POOL_UNIT + n);
            if (!头)
                yy_alloc_fail();
            头->类 = YY_POOL_LARGE;
            头->容量 = n;
            return (char *)头 + YY_POOL_UNIT;
        }
    }
#endif
}

static void yy_mem_free(void *p)
{
#ifdef __SANITIZE_ADDRESS__
    yy_platform_free(p);
#else
    yy_block_header *头;
    size_t 类;
    if (!p)
        return;
    头 = (yy_block_header *)((char *)p - YY_POOL_UNIT);
    类 = 头->类;
    if (类 == YY_POOL_LARGE)
    {
        if (yy_pool_large_bytes + 头->容量 > YY_POOL_LARGE_CACHE)
        {
            yy_platform_free(头);
            return;
        }
        *(void **)p = yy_pool_large;
        yy_pool_large = p;
        yy_pool_large_bytes += 头->容量;
        return;
    }
    *(void **)p = yy_pool_free_list[类];
    yy_pool_free_list[类] = p;
#endif
}

static void *yy_mem_realloc(void *p, size_t n)
{
#ifdef __SANITIZE_ADDRESS__
    void *q = yy_platform_realloc(p, n ? n : 1);
    if (!q)
        yy_alloc_fail();
    return q;
#else
    yy_block_header *头;
    void *q;
    size_t 容量;
    if (!p)
        return yy_alloc(n);
    if (n == 0)
        n = 1;
    头 = (yy_block_header *)((char *)p - YY_POOL_UNIT);
    容量 = 头->容量;
    if (n <= 容量)
        return p;
    q = yy_alloc(n);
    memcpy(q, p, 容量 < n ? 容量 : n);
    /* 增长换下的旧大块直接归还系统堆，不进入缓存，避免历史容量层层堆积；
     * 收集器释放的对象大块才进缓存重复使用。 */
    if (头->类 == YY_POOL_LARGE)
        yy_platform_free(头);
    else
        yy_mem_free(p);
    return q;
#endif
}

static void yy_pool_release(void)
{
#ifndef __SANITIZE_ADDRESS__
    while (yy_pool_chunks)
    {
        yy_pool_chunk *节点 = yy_pool_chunks;
        yy_pool_chunks = 节点->next;
        yy_platform_free(节点->mem);
        yy_platform_free(节点);
    }
    while (yy_pool_large)
    {
        void *p = yy_pool_large;
        yy_pool_large = *(void **)p;
        yy_platform_free((char *)p - YY_POOL_UNIT);
    }
    yy_pool_large_bytes = 0;
    memset(yy_pool_free_list, 0, sizeof yy_pool_free_list);
    memset(yy_pool_cursor, 0, sizeof yy_pool_cursor);
    memset(yy_pool_end, 0, sizeof yy_pool_end);
#endif
}

/* ===== 值构造与类型名 ===== */
static const char *yy_type_name(const yy_value *v)
{
    switch (v->kind)
    {
        case YY_KONG: return "空";
        case YY_SHU: return "数值";
        case YY_ZHENG: return "整数";
        case YY_ZIJIE: return "字节";
        case YY_CHANG: return "长整数";
        case YY_DIZHI: return "地址";
        case YY_WEN: return "文本";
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

static int yy_is_wide_kind(int kind)
{
    return kind == YY_CHANG || kind == YY_DIZHI;
}

static int yy_is_integer_kind(int kind)
{
    return yy_is_int_kind(kind) || yy_is_wide_kind(kind);
}

static int yy_is_num_kind(int kind)
{
    return kind == YY_SHU || yy_is_integer_kind(kind);
}

static double yy_num_as_double(yy_value v)
{
    if (v.kind == YY_SHU)
        return v.num;
    if (yy_is_wide_kind(v.kind))
        return (double)v.wide;
    return (double)v.integer;
}

/* 仅在 yy_need_int 通过后调用。整数与字节的值都保存在 integer 字段。 */
static int32_t yy_int_value(yy_value v)
{
    return v.integer;
}

int32_t yy_get_int(yy_value v)
{
    if (!yy_is_int_kind(v.kind))
        yy_error_type("需要整数或字节，却得到“%s”。", yy_type_name(&v));
    return v.integer;
}

int yy_get_byte(yy_value v)
{
    if (v.kind != YY_ZIJIE)
        yy_error_type("需要字节，却得到“%s”。", yy_type_name(&v));
    return (int)v.integer;
}

int64_t yy_get_long(yy_value v)
{
    if (v.kind != YY_CHANG)
        yy_error_type("需要长整数，却得到“%s”。", yy_type_name(&v));
    return (int64_t)v.wide;
}

uint64_t yy_get_address(yy_value v)
{
    if (v.kind != YY_DIZHI)
        yy_error_type("需要地址，却得到“%s”。", yy_type_name(&v));
    return v.wide;
}

double yy_get_num(yy_value v)
{
    if (!yy_is_num_kind(v.kind))
        yy_error_type("需要数值、整数、长整数或字节，却得到“%s”。", yy_type_name(&v));
    return yy_num_as_double(v);
}

/* 数上下文把整数、长整数与字节转换为浮点数；其他种类保持原样，交由后续运算检查。 */
yy_value yy_num_value(yy_value v)
{
    if (v.kind == YY_ZHENG || v.kind == YY_ZIJIE)
        return yy_num((double)v.integer);
    if (v.kind == YY_CHANG || v.kind == YY_DIZHI)
        return yy_num((double)v.wide);
    return v;
}

yy_value yy_int(int32_t n)
{
    yy_value v = yy_nil();
    v.kind = YY_ZHENG;
    v.integer = n;
    return v;
}

yy_value yy_long(int64_t n)
{
    yy_value v = yy_nil();
    v.kind = YY_CHANG;
    v.wide = (uint64_t)n;
    return v;
}

yy_value yy_address(uint64_t n)
{
    yy_value v = yy_nil();
    v.kind = YY_DIZHI;
    v.wide = n;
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

/* 带载荷的枚举值：载荷存成表对象，枚举值持有它的一份引用。 */
yy_value yy_enum_value_with(const char *enum_name, const char *enum_case, int order,
    yy_value payloads)
{
    yy_value v = yy_enum_value(enum_name, enum_case, order);
    if (payloads.kind == YY_BIAO && payloads.owner)
    {
        v.owner = payloads.owner;
        v.array = payloads.array;
        yy_retain(payloads);
    }
    return v;
}

/* 按案例序号与字段序号取载荷；案例不符或字段越界时报告运行错误。 */
yy_value yy_enum_payload(yy_value v, int case_order, int field_index, const char *field_name)
{
    if (v.kind != YY_MEI)
        yy_error_type("取载荷需要枚举，却得到“%s”。", yy_type_name(&v));
    if (v.enum_order != case_order || !v.array ||
        field_index < 0 || field_index >= v.array->len)
        yy_error_type("案例“%s”没有载荷“%s”。", v.enum_case ? v.enum_case : "",
            field_name ? field_name : "");
    return yy_retain(v.array->items[field_index]);
}

/* ===== 引用计数与根表 ===== */
static yy_value yy_retain(yy_value v)
{
    if (v.owner)
    {
        v.owner->rc++;
        yy_root_sync(v.owner);
    }
    return v;
}

/* 表项引用同时登记内部边，收集器据此区分外部根与表内引用。
 * 标记期间新写入的表项立即着色：被搬动的白色对象不能漏标。 */
static void yy_slot_retain(yy_value v)
{
    yy_retain(v);
    if (v.kind == YY_BIAO && v.owner)
    {
        v.owner->gc_internal++;
        yy_root_sync(v.owner);
        yy_gc_shade(v.owner);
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
        yy_obj **grown = yy_platform_realloc(yy_roots, sizeof(*grown) * next);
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
    /* 根扫描进行中时，被搬到已扫描位置之前的根必须补标。 */
    if (末尾 != o && yy_gc_phase == YY_GC_ROOT)
        yy_gc_shade(末尾);
}

/* 引用计数与内部边数每次变化后调用，保证根表始终等于外部引用为正的对象集合。
 * 标记期间变成根的对象同样要着色，否则它会在本轮被误判为垃圾。 */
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
    if (是根)
        yy_gc_shade(o);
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
    if (o == yy_sweep_cursor)
    {
        yy_sweep_cursor = o->next_all;
        yy_sweep_index = 0;
    }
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

/* ===== 子值遍历与销毁 ===== */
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

/* 从 start 开始最多处理 limit 个子值，返回下一个未处理位置，零表示处理完。
 * 宽表的扫描由此可以分成多段，单段的工作量不随表长增长。 */
static int yy_trace_from(yy_obj *o, int start, int limit, yy_child_fn visit, int *已处理)
{
    yy_array *a;
    int i;
    int 止;
    *已处理 = 0;
    if (!o || o->kind != YY_BIAO)
        return 0;
    a = (yy_array *)o;
    止 = start + limit;
    if (止 > a->len)
        止 = a->len;
    for (i = start; i < 止; i++)
        visit(a->items[i], NULL);
    *已处理 = 止 - start;
    return 止 < a->len ? 止 : 0;
}

/* 释放对象本体，子值由调用方按各自语义处理。 */
static void yy_free_object(yy_obj *o)
{
    if (o->kind == YY_WEN)
    {
        yy_live_strings--;
        yy_mem_free(o);
        return;
    }
    if (o->kind == YY_BIAO)
    {
        yy_array *a = (yy_array *)o;
        yy_mem_free(a->map_slots);
        yy_mem_free(a->items);
        yy_mem_free(a);
        return;
    }
    yy_platform_diag("内部错误：未知的堆对象种类 %d。\n", o->kind);
    yy_platform_abort();
}

static void yy_release_child(yy_value child, void *context)
{
    (void)context;
    yy_slot_release(child);
}

/* 按需增长的对象栈，供销毁使用，避免深链递归消耗调用栈。 */
static void yy_obj_stack_push(yy_obj ***stack, size_t *len, size_t *cap, yy_obj *o)
{
    if (*len == *cap)
    {
        size_t next = *cap ? *cap * 2 : 64;
        yy_obj **grown = yy_platform_realloc(*stack, sizeof(*grown) * next);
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
    yy_platform_free(*stack);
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

/* ===== 释放与赋值 ===== */
static void yy_release(yy_value v)
{
    yy_obj *o = v.owner;
    if (!o)
        return;
    if (o->rc > 1)
    {
        o->rc--;
        yy_root_sync(o);
        if (yy_traceable(o->kind) && yy_gc_pause == 0 && !yy_destroying)
        {
            if (yy_gc_phase == YY_GC_IDLE)
            {
                yy_cycle_hints++;
                if (yy_cycle_hints >= yy_gc_hint_limit())
                {
                    yy_cycle_hints = 0;
                    yy_gc_begin();
                }
            }
            if (yy_gc_phase != YY_GC_IDLE)
                yy_gc_step();
        }
        return;
    }
    o->rc = 0;
    yy_root_sync(o);
    /* 标记栈可能仍持有这个对象，把它留到本轮清扫统一处理。 */
    if ((yy_gc_phase == YY_GC_ROOT || yy_gc_phase == YY_GC_MARK) && yy_traceable(o->kind))
        return;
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

/* ===== 循环收集 ===== */
/* 收集成本随存活对象数增长；提示阈值同步放大，保持均摊成本稳定。 */
static size_t yy_gc_hint_limit(void)
{
    size_t limit = yy_gc_object_count > 0 ? (size_t)yy_gc_object_count / 8 : 0;
    return limit > 8 ? limit : 8;
}

static void yy_mark_stack_push(yy_obj *o, int index)
{
    yy_mark_block *块 = yy_mark_top;
    if (!块 || 块->used == YY_MARK_BLOCK)
    {
        块 = yy_platform_alloc(sizeof(*块));
        if (!块)
            yy_alloc_fail();
        块->prev = yy_mark_top;
        块->used = 0;
        yy_mark_top = 块;
    }
    块->items[块->used].obj = o;
    块->items[块->used].index = index;
    块->used++;
    yy_mark_len++;
}

static yy_mark_item yy_mark_stack_pop(void)
{
    yy_mark_block *块 = yy_mark_top;
    yy_mark_item 项 = 块->items[--块->used];
    yy_mark_len--;
    if (块->used == 0 && 块->prev)
    {
        yy_mark_top = 块->prev;
        yy_platform_free(块);
    }
    return 项;
}

static void yy_mark_stack_release(void)
{
    while (yy_mark_top)
    {
        yy_mark_block *块 = yy_mark_top;
        yy_mark_top = 块->prev;
        yy_platform_free(块);
    }
    yy_mark_len = 0;
}

static void yy_mark_push(yy_obj *o)
{
    o->gc_gen = yy_gc_generation;
    o->gc_gray = 1;
    yy_mark_stack_push(o, 0);
}

/* 标记期间把白色对象着色。根变化与表项写入都走这里，
 * 保证标记开始之后仍然可达的对象不会漏标。 */
static void yy_gc_shade(yy_obj *o)
{
    if (yy_gc_phase != YY_GC_ROOT && yy_gc_phase != YY_GC_MARK)
        return;
    if (o->gc_gen == yy_gc_generation)
        return;
    yy_mark_push(o);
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
    yy_mark_root(o);
}

/* 根扫描单独成段：根表很大时同样按预算分片，不把全部根一次性压入标记栈。 */
static void yy_root_slice(size_t 预算)
{
    while (yy_root_cursor < yy_root_count && 预算 > 0)
    {
        yy_mark_root(yy_roots[yy_root_cursor]);
        yy_root_cursor++;
        预算--;
    }
    if (yy_root_cursor >= yy_root_count)
        yy_gc_phase = YY_GC_MARK;
}

/* 标记把待扫描对象压入标记栈按层展开，环再深也不消耗调用栈；
 * 宽表按子值分段扫描，每次只处理固定预算，剩余的留到下一次释放路径上继续。 */
static void yy_mark_slice(size_t 预算)
{
    long long 剩 = (long long)预算;
    while (yy_mark_len > 0 && 剩 > 0)
    {
        yy_mark_item 项 = yy_mark_stack_pop();
        int 已处理 = 0;
        int 下一;
        项.obj->gc_gray = 0;
        下一 = yy_trace_from(项.obj, 项.index, YY_GC_TRACE_SLICE, yy_mark_child, &已处理);
        剩 -= 已处理 > 0 ? 已处理 : 1;
        if (下一)
        {
            项.obj->gc_gray = 1;
            yy_mark_stack_push(项.obj, 下一);
        }
    }
    if (yy_mark_len == 0)
    {
        yy_mark_stack_release();
        yy_gc_phase = YY_GC_SWEEP;
        yy_sweep_cursor = yy_gc_objects;
        yy_sweep_index = 0;
    }
}

/* 字符串不参与环，只按引用计数回收；清扫段把计数归零的字符串挂入待释放链，
 * 堆释放统一留到释放段，清扫步的工作量因此保持稳定。 */
static void yy_sweep_string(yy_value child)
{
    yy_obj *target = child.owner;
    if (!target)
        return;
    if (target->rc > 1)
    {
        target->rc--;
        return;
    }
    target->rc = 0;
    target->next_all = yy_gc_dead;
    yy_gc_dead = target;
}

static void yy_sweep_child(yy_value child, void *context)
{
    yy_obj *target;
    (void)context;
    if (child.kind != YY_BIAO || !child.owner)
    {
        yy_sweep_string(child);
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
        if (o->gc_gray)
        {
            yy_platform_diag("%s", "内部错误：收集开始前存在未扫描的灰色对象。\n");
            yy_platform_abort();
        }
        if (o->root_index >= 0 &&
            (o->root_index >= (int)yy_root_count || yy_roots[o->root_index] != o))
        {
            yy_platform_diag("内部错误：根表下标 %d 不指向自身。\n", o->root_index);
            yy_platform_abort();
        }
    }
    if (根数 != (long)yy_root_count)
    {
        yy_platform_diag("内部错误：根表有 %ld 项，外部引用为正的对象有 %ld 个。\n",
                (long)yy_root_count, 根数);
        yy_platform_abort();
    }
    for (i = 0; i < yy_root_count; i++)
    {
        if (!(yy_roots[i]->rc > yy_roots[i]->gc_internal))
        {
            yy_platform_diag("内部错误：根表第 %ld 项没有外部引用。\n", (long)i);
            yy_platform_abort();
        }
    }
    for (o = yy_gc_objects; o; o = o->next_all)
        yy_trace_children(o, yy_count_edge, &actual);
    if (recorded != actual)
    {
        yy_platform_diag("内部错误：内部引用计数为 %ld，实际内部边为 %ld。\n", recorded, actual);
        yy_platform_abort();
    }
}
#endif

/* 清扫分两段推进：先沿存活链逐段摘除白色对象并处理它们的出边，
 * 再逐段释放。扫描期间不释放任何表，处理出边时目标对象的代数仍然有效。
 * 宽表同样按子值分段；若游标对象被普通释放摘除，注销路径会先把游标接到下一个对象。 */
static void yy_sweep_slice(size_t 预算)
{
    long long 剩 = (long long)预算;
    while (yy_sweep_cursor && 剩 > 0)
    {
        yy_obj *o = yy_sweep_cursor;
        int 已处理 = 0;
        int 下一;
        if (o->gc_gen == yy_gc_generation)
        {
            yy_sweep_cursor = o->next_all;
            yy_sweep_index = 0;
            剩--;
            continue;
        }
        下一 = yy_trace_from(o, yy_sweep_index, YY_GC_TRACE_SLICE, yy_sweep_child, &已处理);
        剩 -= 已处理 > 0 ? 已处理 : 1;
        if (下一)
        {
            yy_sweep_index = 下一;
            continue;
        }
        yy_sweep_cursor = o->next_all;
        yy_sweep_index = 0;
        yy_gc_unregister(o);
        o->next_all = yy_gc_dead;
        yy_gc_dead = o;
    }
    if (!yy_sweep_cursor)
        yy_gc_phase = YY_GC_FREE;
}

static void yy_free_slice(size_t 预算)
{
    while (yy_gc_dead && 预算 > 0)
    {
        yy_obj *o = yy_gc_dead;
        yy_gc_dead = o->next_all;
        yy_free_object(o);
        预算--;
    }
    if (!yy_gc_dead)
        yy_gc_phase = YY_GC_IDLE;
}

static void yy_gc_step(void)
{
    if (yy_gc_phase == YY_GC_ROOT)
        yy_root_slice(YY_GC_ROOT_WORK);
    else if (yy_gc_phase == YY_GC_MARK)
        yy_mark_slice(YY_GC_MARK_WORK);
    else if (yy_gc_phase == YY_GC_SWEEP)
        yy_sweep_slice(YY_GC_SWEEP_WORK);
    else if (yy_gc_phase == YY_GC_FREE)
        yy_free_slice(YY_GC_FREE_WORK);
}

/* 收集器用代数标记代替清零：每轮换一个新的标记值，内部边计数在写入时增量维护，
 * 所有堆类型共用同一套子值遍历。标记从根表出发，分片推进到清扫与释放。 */
static void yy_gc_begin(void)
{
    yy_gc_generation++;
    if (yy_gc_generation == 0)
    {
        yy_obj *o;
        for (o = yy_gc_objects; o; o = o->next_all)
        {
            o->gc_gen = 0;
            o->gc_gray = 0;
        }
        yy_gc_generation = 1;
    }
#ifndef YY_NDEBUG
    yy_verify_internal();
#endif
    yy_root_cursor = 0;
    yy_gc_phase = YY_GC_ROOT;
}

/* 强制完成一轮收集：程序退出与自检路径使用，正常执行走分片。 */
static void yy_collect_cycles(void)
{
    if (yy_gc_pause != 0 || yy_destroying)
        return;
    if (yy_gc_phase == YY_GC_IDLE)
    {
        if (!yy_gc_objects)
            return;
        yy_gc_begin();
    }
    while (yy_gc_phase == YY_GC_ROOT)
        yy_root_slice(YY_GC_DRAIN);
    while (yy_gc_phase == YY_GC_MARK)
        yy_mark_slice(YY_GC_DRAIN);
    while (yy_gc_phase == YY_GC_SWEEP)
        yy_sweep_slice(YY_GC_DRAIN);
    while (yy_gc_phase == YY_GC_FREE)
        yy_free_slice(YY_GC_DRAIN);
}

/* ===== 作用域与全局槽 ===== */
size_t yy_scope_mark(void)
{
    return yy_scope_count;
}

void yy_scope_bind(yy_value *slot)
{
    if (yy_scope_count == yy_scope_cap)
    {
        yy_scope_cap = yy_scope_cap ? yy_scope_cap * 2 : 64;
        yy_scope_slots = yy_platform_realloc(yy_scope_slots, sizeof(*yy_scope_slots) * yy_scope_cap);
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
        yy_globals = yy_platform_realloc(yy_globals, sizeof(*yy_globals) * yy_global_cap);
        if (!yy_globals)
            yy_alloc_fail();
    }
    yy_globals[yy_global_count++] = slot;
}

/* ===== 文本 ===== */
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
        b->data = yy_platform_realloc(b->data, cap);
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

static size_t yy_format_long(int64_t n, char *buf, size_t cap)
{
    int 长度 = snprintf(buf, cap, "%lld", (long long)n);
    return 长度 > 0 && (size_t)长度 < cap ? (size_t)长度 : 0;
}

static size_t yy_format_address(uint64_t n, char *buf, size_t cap)
{
    int 长度 = snprintf(buf, cap, "%llu", (unsigned long long)n);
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
        case YY_CHANG:
        {
            char buf[32];
            size_t 长度 = yy_format_long((int64_t)v.wide, buf, sizeof buf);
            buf[长度] = '\0';
            return yy_text(buf);
        }
        case YY_DIZHI:
        {
            char buf[32];
            size_t 长度 = yy_format_address(v.wide, buf, sizeof buf);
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
            if (v.array && v.array->len > 0)
            {
                int i;
                yy_buf_put(&文本, "（");
                for (i = 0; i < v.array->len; i++)
                {
                    yy_value 项文本 = yy_to_text(v.array->items[i]);
                    if (i)
                        yy_buf_put(&文本, "、");
                    yy_buf_put(&文本, 项文本.text ? 项文本.text : "");
                    yy_release(项文本);
                }
                yy_buf_put(&文本, "）");
            }
            结果 = yy_text(文本.data);
            yy_platform_free(文本.data);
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
            yy_platform_free(b.data);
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
        p = yy_mem_realloc(p, sizeof *p + cap + 1);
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

/* 独占字符串上原地追加右值的文本形式；显式转换时右值一律按“文本”结果处理。
 * 独占判断失败时回落为常规拼接，由 yy_add 负责类型检查。 */
static void yy_text_append_value(yy_value *slot, yy_value rhs, int 显式)
{
    if (slot->kind == YY_WEN && slot->owner && slot->owner->kind == YY_WEN &&
        slot->owner->rc == 1 &&
        (显式 || rhs.kind == YY_WEN || rhs.kind == YY_SHU || rhs.kind == YY_ZHENG ||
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
        yy_value 结果;
        if (显式 && rhs.kind != YY_WEN)
        {
            yy_value 文本 = yy_to_text(rhs);
            结果 = yy_add(*slot, 文本);
            yy_release(文本);
        }
        else
            结果 = yy_add(*slot, rhs);
        yy_assign(slot, 结果);
        yy_release(结果);
    }
}

static void yy_text_append(yy_value *slot, yy_value rhs)
{
    yy_text_append_value(slot, rhs, 0);
}

/* 显式文本转换追加：右值按“文本”函数的结果处理。 */
static void yy_text_append_text(yy_value *slot, yy_value rhs)
{
    yy_text_append_value(slot, rhs, 1);
}

/* ===== 输出与真值 ===== */
void yy_print_value(yy_value v)
{
    yy_value text = yy_to_text(v);
    const char *数据 = yy_text_data(text);
    yy_platform_write_stdout(数据, strlen(数据));
    yy_release(text);
}

void yy_print_newline(void)
{
    yy_platform_write_stdout("\n", 1);
}

int yy_truth(yy_value v)
{
    switch (v.kind)
    {
        case YY_KONG: return 0;
        case YY_SHU: return v.num != 0.0;
        case YY_ZHENG:
        case YY_ZIJIE: return v.integer != 0;
        case YY_CHANG:
        case YY_DIZHI: return v.wide != 0;
        case YY_WEN: return yy_text_data(v)[0] != '\0';
        case YY_ZHENWEI: return v.boolean;
        case YY_MEI: return 1;
        case YY_BIAO: return v.array->len > 0;
        default: return 0;
    }
}

/* ===== 运算 ===== */
static void yy_need_num(const char *op, yy_value v)
{
    if (!yy_is_num_kind(v.kind) || v.kind == YY_DIZHI)
        yy_error_type("“%s”需要数值、整数、长整数或字节，却得到“%s”。", op, yy_type_name(&v));
}

static void yy_need_int(const char *op, yy_value v)
{
    if (!yy_is_integer_kind(v.kind))
        yy_error_type("“%s”需要整数、长整数、地址或字节，却得到“%s”。", op, yy_type_name(&v));
}

static void yy_need_arith(const char *op, yy_value v)
{
    if (!yy_is_num_kind(v.kind) && v.kind != YY_DIZHI)
        yy_error_type("“%s”需要数值、整数、长整数、地址或字节，却得到“%s”。", op, yy_type_name(&v));
}

static int yy_has_wide(yy_value a, yy_value b)
{
    return yy_is_wide_kind(a.kind) || yy_is_wide_kind(b.kind);
}

static int yy_has_address(yy_value a, yy_value b)
{
    return a.kind == YY_DIZHI || b.kind == YY_DIZHI;
}

static uint64_t yy_integer_as_u64(yy_value v)
{
    if (v.kind == YY_DIZHI || v.kind == YY_CHANG)
        return v.wide;
    if (v.kind == YY_ZIJIE)
        return (uint64_t)(uint32_t)v.integer;
    return (uint64_t)(int64_t)v.integer;
}

static int64_t yy_integer_as_i64(yy_value v)
{
    if (v.kind == YY_DIZHI || v.kind == YY_CHANG)
        return (int64_t)v.wide;
    return (int64_t)v.integer;
}

static yy_value yy_wide_result(yy_value a, yy_value b, uint64_t 结果)
{
    if (yy_has_address(a, b))
        return yy_address(结果);
    return yy_long((int64_t)结果);
}

yy_value yy_add(yy_value a, yy_value b)
{
    if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
    {
        if (yy_has_wide(a, b))
            return yy_wide_result(a, b, yy_integer_as_u64(a) + yy_integer_as_u64(b));
        return yy_int(yy_i32_from_i64((int64_t)a.integer + b.integer));
    }
    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
        return yy_num(yy_num_as_double(a) + yy_num_as_double(b));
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

yy_value yy_join(yy_value a, yy_value b)
{
    if (a.kind == YY_BIAO && a.array && a.array->is_map)
        yy_error_type("“追加”需要表，却得到“%s”。", yy_type_name(&a));
    if (a.kind == YY_BIAO && a.array && !a.array->is_map &&
        (!a.array->record_name || a.array->record_name[0] == '\0'))
    {
        yy_arr_push(a, b);
        return yy_retain(a);
    }
    return yy_add(a, b);
}

yy_value yy_sub(yy_value a, yy_value b)
{
    yy_need_arith("减", a);
    yy_need_arith("减", b);
    if (yy_has_address(a, b))
    {
        if (a.kind == YY_DIZHI && b.kind == YY_DIZHI)
            return yy_long((int64_t)(a.wide - b.wide));
        if (a.kind == YY_DIZHI && yy_is_integer_kind(b.kind))
            return yy_address(a.wide - yy_integer_as_u64(b));
        yy_error_type("“地址”不能作为减法的右操作数。");
        return yy_nil();
    }
    if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
    {
        if (yy_has_wide(a, b))
            return yy_long((int64_t)(yy_integer_as_u64(a) - yy_integer_as_u64(b)));
        return yy_int(yy_i32_from_i64((int64_t)a.integer - b.integer));
    }
    return yy_num(yy_num_as_double(a) - yy_num_as_double(b));
}

yy_value yy_mul(yy_value a, yy_value b)
{
    yy_need_arith("乘", a);
    yy_need_arith("乘", b);
    if (yy_has_address(a, b))
    {
        yy_error_type("地址不能参与乘法。");
        return yy_nil();
    }
    if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
    {
        if (yy_has_wide(a, b))
            return yy_long((int64_t)(yy_integer_as_u64(a) * yy_integer_as_u64(b)));
        return yy_int(yy_i32_from_i64((int64_t)a.integer * b.integer));
    }
    return yy_num(yy_num_as_double(a) * yy_num_as_double(b));
}

static yy_value yy_div_named(const char *op, yy_value a, yy_value b)
{
    yy_need_arith(op, a);
    yy_need_arith(op, b);
    if (yy_has_address(a, b))
    {
        yy_error_type("地址不能参与除法。");
        return yy_nil();
    }
    if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
    {
        if (yy_has_wide(a, b))
        {
            int64_t x = yy_integer_as_i64(a);
            int64_t y = yy_integer_as_i64(b);
            if (y == 0)
                yy_error_math("“%s”的除数不能为零。", op);
            if (x == INT64_MIN && y == -1)
                yy_error_math("长整数除法溢出。");
            return yy_long(x / y);
        }
        if (b.integer == 0)
            yy_error_math("“%s”的除数不能为零。", op);
        if (a.integer == INT32_MIN && b.integer == -1)
            yy_error_math("整数除法溢出。");
        return yy_int(a.integer / b.integer);
    }
    if (yy_num_as_double(b) == 0.0)
        yy_error_math("“%s”的除数不能为零。", op);
    return yy_num(yy_num_as_double(a) / yy_num_as_double(b));
}

yy_value yy_div(yy_value a, yy_value b)
{
    return yy_div_named("除以", a, b);
}

/// “甲除乙”是“以甲除乙”，被除数是乙，除数是甲；错误消息按写法报出运算符名。
yy_value yy_div_by(yy_value a, yy_value b)
{
    return yy_div_named("除", b, a);
}

yy_value yy_mod(yy_value a, yy_value b)
{
    yy_need_arith("余", a);
    yy_need_arith("余", b);
    if (yy_has_address(a, b))
    {
        yy_error_type("地址不能参与取余。");
        return yy_nil();
    }
    if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
    {
        if (yy_has_wide(a, b))
        {
            int64_t x = yy_integer_as_i64(a);
            int64_t y = yy_integer_as_i64(b);
            if (y == 0)
                yy_error_math("取余的除数不能为零。");
            if (x == INT64_MIN && y == -1)
                return yy_long(0);
            return yy_long(x % y);
        }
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
    if (a.kind == YY_CHANG)
        return yy_long((int64_t)(0 - a.wide));
    if (yy_is_int_kind(a.kind))
        return yy_int(yy_i32_from_i64(-(int64_t)a.integer));
    return yy_num(-a.num);
}

yy_value yy_bit_not(yy_value a)
{
    yy_need_int("取反", a);
    if (a.kind == YY_DIZHI)
        return yy_address(~a.wide);
    if (a.kind == YY_CHANG)
        return yy_long((int64_t)~a.wide);
    return yy_int(yy_i32_from_u32(~yy_u32_from_i32(yy_int_value(a))));
}

yy_value yy_bit_and(yy_value a, yy_value b)
{
    yy_need_int("按位与", a);
    yy_need_int("按位与", b);
    if (yy_has_wide(a, b))
        return yy_wide_result(a, b, yy_integer_as_u64(a) & yy_integer_as_u64(b));
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) &
        yy_u32_from_i32(yy_int_value(b))));
}

yy_value yy_bit_or(yy_value a, yy_value b)
{
    yy_need_int("按位或", a);
    yy_need_int("按位或", b);
    if (yy_has_wide(a, b))
        return yy_wide_result(a, b, yy_integer_as_u64(a) | yy_integer_as_u64(b));
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) |
        yy_u32_from_i32(yy_int_value(b))));
}

yy_value yy_bit_xor(yy_value a, yy_value b)
{
    yy_need_int("按位异或", a);
    yy_need_int("按位异或", b);
    if (yy_has_wide(a, b))
        return yy_wide_result(a, b, yy_integer_as_u64(a) ^ yy_integer_as_u64(b));
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) ^
        yy_u32_from_i32(yy_int_value(b))));
}

static int yy_shift_count(yy_value b)
{
    int64_t n;
    yy_need_int("移位", b);
    if (b.kind == YY_DIZHI)
        yy_error_type("移位位数不能是地址。");
    n = yy_integer_as_i64(b);
    if (n < 0 || n > 63)
        yy_error_math("移位位数必须在 0 到 63 之间，却得到 %lld。", (long long)n);
    return (int)n;
}

yy_value yy_shift_left(yy_value a, yy_value b)
{
    int n;
    yy_need_int("左移", a);
    if (a.kind == YY_DIZHI)
        yy_error_type("地址不能参与移位。");
    n = yy_shift_count(b);
    if (a.kind == YY_CHANG)
    {
        if (n > 63)
            yy_error_math("长整数移位位数必须在 0 到 63 之间。");
        return yy_long((int64_t)(a.wide << n));
    }
    if (n > 31)
        yy_error_math("整数移位位数必须在 0 到 31 之间。");
    return yy_int(yy_i32_from_u32(yy_u32_from_i32(yy_int_value(a)) << n));
}

yy_value yy_shift_right(yy_value a, yy_value b)
{
    int n;
    yy_need_int("右移", a);
    if (a.kind == YY_DIZHI)
        yy_error_type("地址不能参与移位。");
    n = yy_shift_count(b);
    if (a.kind == YY_CHANG)
        return yy_long((int64_t)a.wide >> n);
    if (n > 31)
        yy_error_math("整数移位位数必须在 0 到 31 之间。");
    {
        int32_t x = yy_int_value(a);
        uint32_t u = yy_u32_from_i32(x);
        if (x >= 0)
            return yy_int(yy_i32_from_u32(u >> n));
        return yy_int(yy_i32_from_u32(~(~u >> n)));
    }
}

yy_value yy_not(yy_value a)
{
    return yy_bool(!yy_truth(a));
}

static int yy_cmp_integer(yy_value a, yy_value b)
{
    if (yy_has_address(a, b))
    {
        uint64_t x = yy_integer_as_u64(a);
        uint64_t y = yy_integer_as_u64(b);
        if (x < y) return -1;
        if (x > y) return 1;
        return 0;
    }
    if (yy_has_wide(a, b))
    {
        int64_t x = yy_integer_as_i64(a);
        int64_t y = yy_integer_as_i64(b);
        if (x < y) return -1;
        if (x > y) return 1;
        return 0;
    }
    if (a.integer < b.integer) return -1;
    if (a.integer > b.integer) return 1;
    return 0;
}

static int yy_cmp(yy_value a, yy_value b, int *ok)
{
    *ok = 1;
    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
    {
        if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
            return yy_cmp_integer(a, b);
        {
            double x = yy_num_as_double(a);
            double y = yy_num_as_double(b);
            if (x < y) return -1;
            if (x > y) return 1;
            return 0;
        }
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

/* 类型判断：静态度为“任意”的值按运行时类型键比较。
 * 记录与映射的键存放在容器上，枚举存放案例所属的类型键。 */
yy_value yy_type_is(yy_value v, const char *type_name)
{
    const char *key = yy_type_name(&v);
    return yy_bool(type_name && strcmp(key, type_name) == 0);
}

/* 细化校验：谓词结果为假时报告类型错误，通过时返回值本身。 */
yy_value yy_refine(yy_value v, yy_value ok, const char *type_name)
{
    if (!yy_truth(ok))
        yy_error_type("值不符合细化类型“%s”。", type_name ? type_name : "");
    return yy_retain(v);
}

yy_value yy_eq(yy_value a, yy_value b)
{    if (yy_is_num_kind(a.kind) && yy_is_num_kind(b.kind))
    {
        if (yy_is_integer_kind(a.kind) && yy_is_integer_kind(b.kind))
            return yy_bool(yy_cmp_integer(a, b) == 0);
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
        {
            int i;
            if (strcmp(a.enum_name ? a.enum_name : "",
                b.enum_name ? b.enum_name : "") != 0)
                return yy_bool(0);
            if (strcmp(a.enum_case ? a.enum_case : "",
                b.enum_case ? b.enum_case : "") != 0)
                return yy_bool(0);
            if ((a.array ? a.array->len : 0) != (b.array ? b.array->len : 0))
                return yy_bool(0);
            for (i = 0; a.array && i < a.array->len; i++)
                if (!yy_truth(yy_eq(a.array->items[i], b.array->items[i])))
                    return yy_bool(0);
            return yy_bool(1);
        }
        case YY_BIAO: return yy_bool(a.array == b.array);
        default: return yy_bool(0);
    }
}

yy_value yy_ne(yy_value a, yy_value b)
{
    yy_value e = yy_eq(a, b);
    return yy_bool(!e.boolean);
}

/* 逻辑异或：两个真伪值只有一个成立时为真。 */
yy_value yy_log_xor(yy_value a, yy_value b)
{
    return yy_bool(yy_truth(a) != yy_truth(b));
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

/* ===== 表与映射 ===== */
yy_value yy_arr_new(void)
{
    yy_value v = yy_nil();
    yy_array *a = yy_alloc(sizeof *a);
    a->h.rc = 1;
    a->h.kind = YY_BIAO;
    a->h.gc_internal = 0;
    a->h.gc_gen = yy_gc_generation;
    a->h.gc_gray = 0;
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
        a->items = yy_mem_realloc(a->items, sizeof(yy_value) * a->cap);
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
    yy_mem_free(a->map_slots);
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

/* ===== 枚举 =====
 * 值按值复制，类型名与案例名指向生成的 C 字符串常量。 */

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

/* ===== 内置函数 ===== */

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
    yy_error_type("“长度”需要文本或表，却得到“%s”。", yy_type_name(&a[0]));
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
    if (yy_is_integer_kind(a[0].kind) && a[0].kind != YY_DIZHI)
        return yy_num(yy_num_as_double(a[0]));
    if (a[0].kind != YY_WEN)
        yy_error_type("“数值”需要文本、数值、整数、长整数或字节，却得到“%s”。", yy_type_name(&a[0]));
    d = strtod(yy_text_data(a[0]), &end);
    while (*end == ' ' || *end == '\t' || *end == '\n' || *end == '\r')
        end++;
    if (end == yy_text_data(a[0]) || *end != '\0')
        yy_error_type("无法把“%s”解释为数值。", yy_text_data(a[0]));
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
    if (a[0].kind == YY_CHANG || a[0].kind == YY_DIZHI)
    {
        int64_t x = (int64_t)a[0].wide;
        if (x < INT32_MIN || x > INT32_MAX)
            yy_error_type("数值超出整数范围。");
        return yy_int((int32_t)x);
    }
    if (a[0].kind != YY_SHU)
        yy_error_type("“整数”需要数值、整数、长整数、地址或字节，却得到“%s”。", yy_type_name(&a[0]));
    d = a[0].num;
    if (!isfinite(d) || d <= -2147483649.0 || d >= 2147483648.0)
        yy_error_type("数值超出整数范围。");
    return yy_int((int32_t)d);
}

static yy_value yy_b_long(yy_value *a, int n)
{
    yy_check_arity("长整数", n, 1, 1);
    if (a[0].kind == YY_CHANG)
        return a[0];
    if (a[0].kind == YY_DIZHI)
        return yy_long((int64_t)a[0].wide);
    if (a[0].kind == YY_ZHENG || a[0].kind == YY_ZIJIE)
        return yy_long((int64_t)a[0].integer);
    if (a[0].kind == YY_SHU)
    {
        double d = a[0].num;
        if (!isfinite(d) || d != floor(d) ||
            d < -9.223372036854776e18 || d >= 9.223372036854776e18)
            yy_error_type("数值超出长整数范围。");
        return yy_long((int64_t)d);
    }
    yy_error_type("“长整数”需要数值、整数、长整数、地址或字节，却得到“%s”。", yy_type_name(&a[0]));
    return yy_nil();
}

static yy_value yy_b_address(yy_value *a, int n)
{
    yy_check_arity("地址", n, 1, 1);
    if (a[0].kind == YY_DIZHI)
        return a[0];
    if (a[0].kind == YY_CHANG)
        return yy_address(a[0].wide);
    if (a[0].kind == YY_ZHENG || a[0].kind == YY_ZIJIE)
        return yy_address((uint64_t)(int64_t)a[0].integer);
    yy_error_type("“地址”需要整数、长整数、地址或字节，却得到“%s”。", yy_type_name(&a[0]));
    return yy_nil();
}

static yy_value yy_b_byte(yy_value *a, int n)
{
    int 值;
    yy_check_arity("字节", n, 1, 1);
    if (a[0].kind == YY_ZIJIE)
        return a[0];
    if (a[0].kind == YY_ZHENG)
        值 = (int)a[0].integer;
    else if (a[0].kind == YY_CHANG || a[0].kind == YY_DIZHI)
    {
        int64_t x = (int64_t)a[0].wide;
        if (x < 0 || x > 255)
            yy_error_type("字节必须在 0 到 255 之间，却得到 %lld。", (long long)x);
        值 = (int)x;
    }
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
        yy_error_type("“字节”需要数值、整数、长整数、地址或字节，却得到“%s”。", yy_type_name(&a[0]));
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
    if (v.kind == YY_CHANG)
    {
        int64_t x = (int64_t)v.wide;
        if (x < INT32_MIN || x > INT32_MAX)
            yy_error_type("“%s”的序号超出整数范围。", fname);
        return (int)x;
    }
    if (v.kind == YY_SHU)
    {
        double d = v.num;
        if (!isfinite(d) || d != floor(d) || d < (double)INT32_MIN || d > (double)INT32_MAX)
            yy_error_type("“%s”的序号应为整数。", fname);
        return (int)d;
    }
    yy_error_type("“%s”的序号应为数值、整数、长整数或字节。", fname);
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

static double yy_math_arg(const char *fname, yy_value *a)
{
    if (!yy_is_num_kind(a[0].kind) || a[0].kind == YY_DIZHI)
        yy_error_type("“%s”需要数值、整数、长整数或字节，却得到“%s”。", fname, yy_type_name(&a[0]));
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
    return yy_num((double)yy_platform_random() / ((double)YY_PLATFORM_RANDOM_MAX + 1.0));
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

/* ===== 内存映射与端口访问 ===== */
static volatile uint8_t *yy_memory_byte(yy_value 地址)
{
    if (地址.kind != YY_DIZHI)
        yy_error_type("内存访问需要地址，却得到“%s”。", yy_type_name(&地址));
    return (volatile uint8_t *)(uintptr_t)地址.wide;
}

static yy_value yy_b_load8(yy_value *a, int n)
{
    yy_check_arity("读内存字节", n, 1, 1);
    return yy_byte(*yy_memory_byte(a[0]));
}

static yy_value yy_b_store8(yy_value *a, int n)
{
    yy_check_arity("写内存字节", n, 2, 2);
    *yy_memory_byte(a[0]) = (uint8_t)yy_get_byte(a[1]);
    return yy_nil();
}

static yy_value yy_b_load16(yy_value *a, int n)
{
    volatile uint16_t *p;
    yy_check_arity("读内存半字", n, 1, 1);
    p = (volatile uint16_t *)(uintptr_t)yy_memory_byte(a[0]);
    return yy_int((int32_t)*p);
}

static yy_value yy_b_store16(yy_value *a, int n)
{
    volatile uint16_t *p;
    yy_check_arity("写内存半字", n, 2, 2);
    p = (volatile uint16_t *)(uintptr_t)yy_memory_byte(a[0]);
    *p = (uint16_t)yy_get_int(a[1]);
    return yy_nil();
}

static yy_value yy_b_load32(yy_value *a, int n)
{
    volatile uint32_t *p;
    yy_check_arity("读内存双字", n, 1, 1);
    p = (volatile uint32_t *)(uintptr_t)yy_memory_byte(a[0]);
    return yy_int((int32_t)*p);
}

static yy_value yy_b_store32(yy_value *a, int n)
{
    volatile uint32_t *p;
    yy_check_arity("写内存双字", n, 2, 2);
    p = (volatile uint32_t *)(uintptr_t)yy_memory_byte(a[0]);
    *p = (uint32_t)yy_get_int(a[1]);
    return yy_nil();
}

static yy_value yy_b_load64(yy_value *a, int n)
{
    volatile uint64_t *p;
    yy_check_arity("读内存长字", n, 1, 1);
    p = (volatile uint64_t *)(uintptr_t)yy_memory_byte(a[0]);
    return yy_long((int64_t)*p);
}

static yy_value yy_b_store64(yy_value *a, int n)
{
    volatile uint64_t *p;
    yy_check_arity("写内存长字", n, 2, 2);
    p = (volatile uint64_t *)(uintptr_t)yy_memory_byte(a[0]);
    *p = (uint64_t)yy_get_long(a[1]);
    return yy_nil();
}

static yy_value yy_b_load_num(yy_value *a, int n)
{
    volatile double *p;
    yy_check_arity("读内存数值", n, 1, 1);
    p = (volatile double *)(uintptr_t)yy_memory_byte(a[0]);
    return yy_num(*p);
}

static yy_value yy_b_store_num(yy_value *a, int n)
{
    volatile double *p;
    yy_check_arity("写内存数值", n, 2, 2);
    p = (volatile double *)(uintptr_t)yy_memory_byte(a[0]);
    *p = yy_get_num(a[1]);
    return yy_nil();
}

#if defined(__x86_64__) || defined(__i386__)
static uint8_t yy_port_in8(uint16_t port)
{
    uint8_t 值;
    __asm__ __volatile__("inb %w1, %0" : "=a"(值) : "Nd"(port));
    return 值;
}

static void yy_port_out8(uint16_t port, uint8_t 值)
{
    __asm__ __volatile__("outb %0, %w1" : : "a"(值), "Nd"(port));
}

static uint32_t yy_port_in32(uint16_t port)
{
    uint32_t 值;
    __asm__ __volatile__("inl %w1, %0" : "=a"(值) : "Nd"(port));
    return 值;
}

static void yy_port_out32(uint16_t port, uint32_t 值)
{
    __asm__ __volatile__("outl %0, %w1" : : "a"(值), "Nd"(port));
}
#endif

static void yy_need_port(uint16_t *端口)
{
#if defined(__x86_64__) || defined(__i386__)
    (void)端口;
#else
    yy_error_type("端口访问只支持 x86 架构。");
#endif
}

static yy_value yy_b_port_read8(yy_value *a, int n)
{
    uint16_t 端口;
    yy_check_arity("读端口字节", n, 1, 1);
    端口 = (uint16_t)yy_get_int(a[0]);
#if defined(__x86_64__) || defined(__i386__)
    return yy_byte(yy_port_in8(端口));
#else
    yy_need_port(&端口);
    return yy_nil();
#endif
}

static yy_value yy_b_port_write8(yy_value *a, int n)
{
    uint16_t 端口;
    yy_check_arity("写端口字节", n, 2, 2);
    端口 = (uint16_t)yy_get_int(a[0]);
#if defined(__x86_64__) || defined(__i386__)
    yy_port_out8(端口, (uint8_t)yy_get_byte(a[1]));
#else
    yy_need_port(&端口);
#endif
    return yy_nil();
}

static yy_value yy_b_port_read32(yy_value *a, int n)
{
    uint16_t 端口;
    yy_check_arity("读端口双字", n, 1, 1);
    端口 = (uint16_t)yy_get_int(a[0]);
#if defined(__x86_64__) || defined(__i386__)
    return yy_int((int32_t)yy_port_in32(端口));
#else
    yy_need_port(&端口);
    return yy_nil();
#endif
}

static yy_value yy_b_port_write32(yy_value *a, int n)
{
    uint16_t 端口;
    yy_check_arity("写端口双字", n, 2, 2);
    端口 = (uint16_t)yy_get_int(a[0]);
#if defined(__x86_64__) || defined(__i386__)
    yy_port_out32(端口, (uint32_t)yy_get_int(a[1]));
#else
    yy_need_port(&端口);
#endif
    return yy_nil();
}

static yy_value yy_b_memory_barrier(yy_value *a, int n)
{
    yy_check_arity("内存屏障", n, 0, 0);
    (void)a;
#if defined(__GNUC__) || defined(__clang__)
    __asm__ __volatile__("" ::: "memory");
#elif defined(_MSC_VER)
    _ReadWriteBarrier();
#endif
    return yy_nil();
}

static yy_value yy_b_text_address(yy_value *a, int n)
{
    yy_check_arity("文本地址", n, 1, 1);
    if (a[0].kind != YY_WEN)
        yy_error_type("“文本地址”需要文本，却得到“%s”。", yy_type_name(&a[0]));
    return yy_address((uint64_t)(uintptr_t)yy_text_data(a[0]));
}

static yy_value yy_b_command_argument_count(yy_value *a, int n)
{
    yy_check_arity("命令行参数个数", n, 0, 0);
    (void)a;
    return yy_num((double)yy_argument_count);
}

static yy_value yy_b_command_arguments(yy_value *a, int n)
{
    yy_value 表;
    int i;
    yy_check_arity("命令行参数", n, 0, 0);
    (void)a;
    表 = yy_arr_new();
    for (i = 0; i < yy_argument_count; ++i)
        yy_arr_push(表, yy_text(yy_arguments[i + 1]));
    return 表;
}

static const yy_builtin yy_builtins[] = {
    {"长度", 1, 1, yy_b_len},
    {"文本", 1, 1, yy_b_text},
    {"数值", 1, 1, yy_b_num},
    {"整数", 1, 1, yy_b_integer},
    {"长整数", 1, 1, yy_b_long},
    {"地址", 1, 1, yy_b_address},
    {"字节", 1, 1, yy_b_byte},
    {"类型", 1, 1, yy_b_type},
    {"项", 2, 2, yy_b_item},
    {"置项", 3, 3, yy_b_setitem},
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
    {"读内存字节", 1, 1, yy_b_load8},
    {"写内存字节", 2, 2, yy_b_store8},
    {"读内存半字", 1, 1, yy_b_load16},
    {"写内存半字", 2, 2, yy_b_store16},
    {"读内存双字", 1, 1, yy_b_load32},
    {"写内存双字", 2, 2, yy_b_store32},
    {"读内存长字", 1, 1, yy_b_load64},
    {"写内存长字", 2, 2, yy_b_store64},
    {"读端口字节", 1, 1, yy_b_port_read8},
    {"写端口字节", 2, 2, yy_b_port_write8},
    {"读端口双字", 1, 1, yy_b_port_read32},
    {"写端口双字", 2, 2, yy_b_port_write32},
    {"内存屏障", 0, 0, yy_b_memory_barrier},
    {"命令行参数个数", 0, 0, yy_b_command_argument_count},
    {"命令行参数", 0, 0, yy_b_command_arguments},
    {"文本地址", 1, 1, yy_b_text_address},
    {"读内存数值", 1, 1, yy_b_load_num},
    {"写内存数值", 2, 2, yy_b_store_num},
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

/* ===== 生命周期 ===== */
void yy_init(void)
{
    if (yy_inited)
        return;
    yy_inited = 1;
    yy_platform_init();
    yy_stack_probe_init();
    yy_platform_randomize();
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
    /* 分片收集会延后销毁标记期间计数归零的对象，退出时反复收集直到清空。 */
    while (yy_gc_object_count > 0)
    {
        long 前 = yy_gc_object_count;
        yy_collect_cycles();
        if (yy_gc_object_count >= 前)
            break;
    }
    yy_platform_free(yy_scope_slots);
    yy_scope_slots = NULL;
    yy_scope_count = 0;
    yy_scope_cap = 0;
    yy_platform_free(yy_globals);
    yy_globals = NULL;
    yy_global_count = 0;
    yy_global_cap = 0;
    yy_mark_stack_release();
    yy_platform_free(yy_destroy_stack);
    yy_destroy_stack = NULL;
    yy_destroy_len = 0;
    yy_destroy_cap = 0;
    yy_pool_release();
}
