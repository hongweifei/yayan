module 套件.裸机项目;

import std.algorithm : canFind;
import std.file : copy, exists, isFile, mkdirRecurse;
import std.path : buildPath;
import std.process : environment;
import std.stdio : writeln;

import 支持;

private bool 有文件(string 路径)
{
    return exists(路径) && isFile(路径);
}

private string 环境或默认(string 名称, string 默认值)
{
    auto 值 = environment.get(名称);
    return 值.length > 0 ? 值 : 默认值;
}

private bool 裸机工具可用()
{
    version (Windows)
    {
        auto 编译器 = 环境或默认("YAYAN_CLANG", `C:\Program Files\LLVM\bin\clang.exe`);
        auto 库目录 = 环境或默认("雅言PICOLIBC",
            环境或默认("YAYAN_PICOLIBC", `C:\BuildTools\picolibc\install-pic`));
        auto limine = 环境或默认("雅言LIMINE",
            环境或默认("YAYAN_LIMINE", `C:\BuildTools\limine`));
        auto xorriso = 环境或默认("雅言XORRISO",
            环境或默认("YAYAN_XORRISO", `C:\BuildTools\xorriso\xorriso.exe`));
        auto qemu = 环境或默认("雅言QEMU",
            环境或默认("YAYAN_QEMU", `C:\Program Files\qemu\qemu-system-x86_64.exe`));
        return 有文件(编译器) &&
            有文件(buildPath(库目录, "lib", "libc.a")) &&
            有文件(buildPath(limine, "limine.exe")) &&
            有文件(xorriso) &&
            有文件(qemu);
    }
    else
        return false;
}

void 测试裸机项目()
{
    if (!裸机工具可用())
    {
        writeln("跳过裸机项目测试：缺少 clang、picolibc、Limine、xorriso 或 QEMU。");
        return;
    }

    const 根 = buildPath(临时, "裸机项目");
    mkdirRecurse(buildPath(根, "源"));
    写文本(buildPath(根, "模块", "工具.雅"), `值是一个函数，它返回九。` ~ "\n");
    写文本(buildPath(根, "源", "主程序.雅"),
        `引《工具》。` ~ "\n\n" ~ `输出求值。` ~ "\n");
    写文本(buildPath(根, "测试", "主程序.雅"), `以假求断言。` ~ "\n");
    写文本(buildPath(根, "项目.json"),
        `{` ~ "\n" ~
        `  "项目": { "名称": "裸机项目", "入口": "源/主程序.雅" },` ~ "\n" ~
        `  "模块": { "搜索路径": ["源", "模块"] },` ~ "\n" ~
        `  "测试": { "入口": "测试/主程序.雅" }` ~ "\n" ~
        `}` ~ "\n");

    const 镜像 = buildPath(根, "构建", "裸机项目.iso");
    const 内核 = buildPath(根, "构建", "裸机项目.elf");
    const 构建 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(构建.码 == 0 && 镜像.exists && 内核.exists &&
         构建.输出.canFind("已生成裸机镜像"),
         "裸机项目：项目构建应生成 ISO 与 ELF");

    const 运行 = 运行项目(根, "运行", ["--目标", "裸机"]);
    断言(运行.码 == 0 && 运行.输出.canFind("9"),
         "裸机项目：运行应启动 QEMU 并输出模块结果");

    const 缓存 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(缓存.码 == 0 && 缓存.输出.canFind("已是最新"),
         "裸机项目：输入未变时应复用裸机缓存");

    const 测试 = 运行项目(根, "测试", ["--目标", "裸机", "--强制"]);
    断言(测试.码 == 2 && 测试.输出.canFind("[R4001]"),
         "裸机项目：测试断言失败应通过 QEMU 退出码返回 2");

    测试定制裸机();
}

private void 测试定制裸机()
{
    const 根 = buildPath(临时, "裸机定制");
    const 默认目录 = buildPath(项目根, "运行库", "裸机", "x86_64");
    mkdirRecurse(buildPath(根, "源"));
    mkdirRecurse(buildPath(根, "bsp"));
    copy(buildPath(默认目录, "启动.S"), buildPath(根, "bsp", "启动.S"));
    copy(buildPath(默认目录, "平台.c"), buildPath(根, "bsp", "平台.c"));
    copy(buildPath(默认目录, "链接.ld"), buildPath(根, "bsp", "链接.ld"));
    copy(buildPath(默认目录, "limine.conf"), buildPath(根, "bsp", "limine.conf"));

    写文本(buildPath(根, "bsp", "额外.c"),
        `#include <stdint.h>` ~ "\n" ~
        `static uint64_t yy_test_buffer[4];` ~ "\n" ~
        `int32_t yy_custom_value(void) { return 1234; }` ~ "\n" ~
        `uint64_t yy_buffer_address(void) { return (uint64_t)(uintptr_t)yy_test_buffer; }` ~ "\n");
    写文本(buildPath(根, "bsp", "额外.S"),
        `.text` ~ "\n" ~
        `.global yy_assembly_value` ~ "\n" ~
        `yy_assembly_value:` ~ "\n" ~
        `    mov $4321, %eax` ~ "\n" ~
        `    ret` ~ "\n");
    写文本(buildPath(根, "源", "主程序.雅"),
        `“定制 BSP 与底层访问”。` ~ "\n" ~
        `外部函数 西值，返回 整数，外部名 “yy_custom_value”。` ~ "\n" ~
        `外部函数 汇编值，返回 整数，外部名 “yy_assembly_value”。` ~ "\n" ~
        `外部函数 缓冲地址，返回 地址，外部名 “yy_buffer_address”。` ~ "\n" ~
        `址（地址）为求缓冲地址。` ~ "\n" ~
        `以址、0x1122334455667788求写内存长字。` ~ "\n" ~
        `输出“内存：”，址的读内存长字，“。”。` ~ "\n" ~
        `求内存屏障。` ~ "\n" ~
        `输出“C 值：”，求西值，“。”。` ~ "\n" ~
        `输出“汇编值：”，求汇编值，“。”。` ~ "\n" ~
        `输出“定制完成”。` ~ "\n");
    写文本(buildPath(根, "项目.json"),
        `{` ~ "\n" ~
        `  "项目": { "名称": "裸机定制", "入口": "源/主程序.雅" },` ~ "\n" ~
        `  "裸机": {` ~ "\n" ~
        `    "启动": "bsp/启动.S",` ~ "\n" ~
        `    "平台": "bsp/平台.c",` ~ "\n" ~
        `    "链接": "bsp/链接.ld",` ~ "\n" ~
        `    "引导": "bsp/limine.conf",` ~ "\n" ~
        `    "C源": ["bsp/额外.c"],` ~ "\n" ~
        `    "汇编源": ["bsp/额外.S"],` ~ "\n" ~
        `    "堆": 8` ~ "\n" ~
        `  }` ~ "\n" ~
        `}` ~ "\n");

    const 构建 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(构建.码 == 0, "裸机定制：自定义 BSP、附加 C 源与汇编源应构建成功");
    const 运行 = 运行项目(根, "运行", ["--目标", "裸机"]);
    断言(运行.码 == 0 &&
         运行.输出.canFind("内存：1234605616436508552。") &&
         运行.输出.canFind("C 值：1234。") &&
         运行.输出.canFind("汇编值：4321。") &&
         运行.输出.canFind("定制完成"),
         "裸机定制：内存读写、外部 C 函数与汇编函数应可用");

    const 改前 = 运行项目(根, "构建", ["--目标", "裸机"]);
    写文本(buildPath(根, "bsp", "额外.c"),
        `#include <stdint.h>` ~ "\n" ~
        `static uint64_t yy_test_buffer[4];` ~ "\n" ~
        `int32_t yy_custom_value(void) { return 4321; }` ~ "\n" ~
        `uint64_t yy_buffer_address(void) { return (uint64_t)(uintptr_t)yy_test_buffer; }` ~ "\n");
    const 改后 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(改前.码 == 0 && 改前.输出.canFind("已是最新") &&
         改后.码 == 0 && !改后.输出.canFind("已是最新"),
         "裸机定制：附加 C 源变化应使裸机缓存失效");
}
