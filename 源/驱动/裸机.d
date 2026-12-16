module 驱动.裸机;

import std.file : copy, exists, isFile, mkdirRecurse, read, readText, remove,
    rmdirRecurse, write;
import std.conv : to;
import std.format : format;
import std.path : baseName, buildPath, dirName, setExtension;
import std.process : Config, environment, execute, spawnProcess, wait;
import std.random : uniform;
import std.stdio : File, stderr, stdin, stdout, writeln;

import core.thread : Thread;
import core.time : msecs;

import 后端.C.后端 : C后端;
import 后端.C.裸机 : 启动源, 平台源, 链接脚本, 引导配置;
import 前端.分析 : 分析源文件;
import 前端.编译状态 : 包规则;
import 驱动.构建模式 : 构建模式;
import 驱动.工具链 : 编译器, 找C编译器;
import 驱动.目标 : 编译目标, 解析目标;
import 驱动.平台 : 查程序, 可执行后缀;
import 驱动.项目模型 : 裸机配置;

private string 取环境(string[] 名称)
{
    foreach (名; 名称)
    {
        auto 值 = environment.get(名);
        if (值.length > 0)
            return 值;
    }
    return "";
}

private string 默认裸机库目录()
{
    version (Windows)
        return `C:\BuildTools\picolibc\install-pic`;
    else
        return "/usr/local/lib/picolibc";
}

private string 默认Limine目录()
{
    version (Windows)
        return `C:\BuildTools\limine`;
    else
        return "/usr/local/share/limine";
}

private string 默认Xorriso()
{
    version (Windows)
        return `C:\BuildTools\xorriso\xorriso.exe`;
    else
        return "";
}

private bool 检查文件(string 路径, string 说明)
{
    if (!exists(路径) || !isFile(路径))
    {
        stderr.writeln("找不到" ~ 说明 ~ "：" ~ 路径);
        return false;
    }
    return true;
}

/// 裸机构建的子进程环境，临时文件指向本次构建目录。
private string[string] 子环境;

private bool 执行命令(string[] 命令, string 说明, out string 输出, string 工作目录 = null)
{
    try
    {
        auto 结果 = execute(命令, 子环境, Config.none, ulong.max, 工作目录);
        输出 = 结果.output;
        if (结果.status != 0)
        {
            stderr.writeln(说明 ~ "失败：");
            if (输出.length > 0)
                stderr.write(输出);
            return false;
        }
        return true;
    }
    catch (Exception e)
    {
        stderr.writeln("无法启动" ~ 说明 ~ "：" ~ e.msg);
        return false;
    }
}

private string 找链接器(string clang路径)
{
    auto 链接器 = 查程序("ld.lld");
    if (链接器.length > 0)
        return 链接器;
    auto 相邻 = buildPath(dirName(clang路径), "ld.lld" ~ 可执行后缀());
    if (exists(相邻) && isFile(相邻))
        return 相邻;
    return "";
}

private string 找Limine()
{
    auto 目录 = 取环境(["YAYAN_LIMINE", "雅言LIMINE"]);
    if (目录.length == 0)
        目录 = 默认Limine目录();
    auto 名称 = "limine" ~ 可执行后缀();
    return buildPath(目录, 名称);
}

private string 找Xorriso()
{
    auto 路径 = 取环境(["YAYAN_XORRISO", "雅言XORRISO"]);
    if (路径.length > 0)
        return 路径;
    auto 程序 = 查程序("xorriso");
    if (程序.length > 0)
        return 程序;
    return 默认Xorriso();
}

private string 找QEMU()
{
    auto 路径 = 取环境(["YAYAN_QEMU", "雅言QEMU"]);
    if (路径.length > 0)
        return 路径;
    auto 程序 = 查程序("qemu-system-x86_64");
    if (程序.length > 0)
        return 程序;
    version (Windows)
    {
        auto 已知 = `C:\Program Files\qemu\qemu-system-x86_64.exe`;
        if (exists(已知) && isFile(已知))
            return 已知;
    }
    return "";
}

private 编译器 选择裸机编译器()
{
    auto 编译器实例 = 找C编译器();
    if (编译器实例.类型 != "clang")
    {
        version (Windows)
        {
            auto 已知 = `C:\Program Files\LLVM\bin\clang.exe`;
            if (exists(已知))
                编译器实例 = 编译器(已知, "clang");
        }
    }
    return 编译器实例;
}

private string 裸机库目录()
{
    auto 目录 = 取环境(["YAYAN_PICOLIBC", "雅言PICOLIBC"]);
    return 目录.length > 0 ? 目录 : 默认裸机库目录();
}

private string 裸机堆兆字节()
{
    auto 值 = 取环境(["YAYAN_BAREMETAL_HEAP_MB", "雅言裸机堆"]);
    return 值.length > 0 ? 值 : "128";
}

/// 读取项目提供的裸机文件；空路径表示使用编译器内嵌的默认文件。
private string 读取裸机文件(string 路径, string 默认内容, string 描述)
{
    if (路径.length == 0)
        return 默认内容;
    if (!exists(路径) || !isFile(路径))
        throw new Exception("找不到裸机" ~ 描述 ~ "：“" ~ 路径 ~ "”。");
    return cast(string)read(路径);
}

private string[] 裸机附加源(裸机配置 配置)
{
    string[] 结果;
    结果 ~= 配置.C源文件;
    结果 ~= 配置.汇编源文件;
    return 结果;
}

/// 影响裸机产物的工具链、启动代码、链接脚本、附加源与内存配置。
string 裸机配置文本(裸机配置 配置 = 裸机配置.init)
{
    auto 编译器实例 = 选择裸机编译器();
    auto 链接器 = 找链接器(编译器实例.路径);
    auto 启动内容 = 读取裸机文件(配置.启动文件, 启动源, "启动代码");
    auto 平台内容 = 读取裸机文件(配置.平台文件, 平台源, "平台代码");
    auto 链接内容 = 读取裸机文件(配置.链接文件, 链接脚本, "链接脚本");
    auto 引导内容 = 读取裸机文件(配置.引导文件, 引导配置, "引导配置");
    auto 堆 = 配置.堆兆字节.length > 0 ? 配置.堆兆字节 : 裸机堆兆字节();
    auto 文本 = 启动内容 ~ "\n" ~ 平台内容 ~ "\n" ~ 链接内容 ~ "\n" ~ 引导内容 ~
        "\n" ~ 编译器实例.路径 ~ "\n" ~ 链接器 ~ "\n" ~ 裸机库目录() ~
        "\n" ~ 找Limine() ~ "\n" ~ 找Xorriso() ~ "\n" ~ 堆;
    foreach (路径; 裸机附加源(配置))
    {
        if (!exists(路径) || !isFile(路径))
            throw new Exception("找不到裸机附加源：“" ~ 路径 ~ "”。");
        文本 ~= "\n" ~ 路径 ~ "\n" ~ cast(string)read(路径);
    }
    return 文本;
}

private int 裸机退出码(int qemu状态)
{
    const 基数 = 0x21;
    if (qemu状态 >= 基数 && qemu状态 <= 基数 + 30 && (qemu状态 - 基数) % 2 == 0)
        return (qemu状态 - 基数) / 2;
    return qemu状态 == 0 ? 1 : qemu状态;
}

private bool 删除临时文件(string 路径)
{
    foreach (尝试; 0 .. 20)
    {
        try
        {
            remove(路径);
            if (!exists(路径))
                return true;
        }
        catch (Exception)
        {
        }
        Thread.sleep(50.msecs);
    }
    return false;
}

private void 清空临时文件(string 路径)
{
    try
    {
        File(路径, "w").close();
    }
    catch (Exception)
    {
    }
}

/// 启动 QEMU，把串口接到当前终端；QEMU 退出后还原客机退出码。
int 运行裸机(string 镜像)
{
    if (!exists(镜像) || !isFile(镜像))
    {
        stderr.writeln("找不到裸机镜像：" ~ 镜像);
        return 1;
    }
    auto qemu = 找QEMU();
    if (qemu.length == 0)
    {
        stderr.writeln("找不到 QEMU，请安装 qemu-system-x86_64，或设置“雅言QEMU”。");
        return 1;
    }
    auto 临时镜像 = buildPath(dirName(镜像), ".yayan-qemu.iso");
    write(临时镜像, read(镜像));
    scope (exit)
    {
        if (!删除临时文件(临时镜像))
            清空临时文件(临时镜像);
    }
    auto 内存 = 取环境(["YAYAN_QEMU_MEMORY", "雅言QEMU内存"]);
    if (内存.length == 0)
        内存 = "256M";
    string[] 命令 = [
        qemu,
        "-M", "q35",
        "-m", 内存,
        "-cdrom", baseName(临时镜像),
        "-boot", "d",
        "-serial", "stdio",
        "-display", "none",
        "-monitor", "none",
        "-no-reboot",
        "-device", "isa-debug-exit,iobase=0x501,iosize=0x04",
    ];
    try
    {
        stdout.flush();
        stderr.flush();
        auto 进程 = spawnProcess(命令, stdin, stdout, stderr, null, Config.none,
            dirName(临时镜像));
        return 裸机退出码(wait(进程));
    }
    catch (Exception e)
    {
        throw new Exception("无法运行 QEMU：" ~ e.msg);
    }
}

/// 把生成的 C 编译为 x86_64 裸机 ELF，再打包成 Limine ISO。
int 编译裸机(string 源文件, string 输出, string[] 模块路径, bool 保留C,
    string 语言, 构建模式 模式, string[][string] 包搜索路径 = null,
    包规则[string] 包规则表 = null, string 根包名 = "",
    裸机配置 配置 = 裸机配置.init)
{
    if (!exists(源文件))
    {
        stderr.writeln("找不到源文件：" ~ 源文件);
        return 1;
    }

    auto 启动内容 = 读取裸机文件(配置.启动文件, 启动源, "启动代码");
    auto 平台内容 = 读取裸机文件(配置.平台文件, 平台源, "平台代码");
    auto 链接内容 = 读取裸机文件(配置.链接文件, 链接脚本, "链接脚本");
    auto 引导内容 = 读取裸机文件(配置.引导文件, 引导配置, "引导配置");
    foreach (路径; 裸机附加源(配置))
    {
        if (!exists(路径) || !isFile(路径))
        {
            stderr.writeln("找不到裸机附加源：" ~ 路径);
            return 1;
        }
    }

    auto 语法树 = 分析源文件(源文件, 模块路径, true, 包搜索路径, 语言, null,
        包规则表, 根包名);
    auto C源 = (new C后端(模式 == 构建模式.调试)).生成(语法树);

    auto 编译器实例 = 选择裸机编译器();
    if (编译器实例.类型 != "clang")
    {
        stderr.writeln("裸机目标需要 clang 作为 C 编译器。");
        return 1;
    }

    auto 链接器 = 找链接器(编译器实例.路径);
    if (链接器.length == 0)
    {
        stderr.writeln("找不到链接器 ld.lld。");
        return 1;
    }
    if (!检查文件(链接器, "链接器 ld.lld"))
        return 1;

    auto 库目录 = 裸机库目录();
    auto 头目录 = buildPath(库目录, "include");
    auto 静态库 = buildPath(库目录, "lib", "libc.a");
    if (!检查文件(buildPath(头目录, "stdio.h"), "picolibc 头文件"))
        return 1;
    if (!检查文件(静态库, "picolibc 静态库"))
        return 1;

    auto limine = 找Limine();
    if (!检查文件(limine, "Limine 工具"))
        return 1;
    auto limine目录 = dirName(limine);
    auto BIOS光盘 = buildPath(limine目录, "limine-bios-cd.bin");
    auto BIOS系统 = buildPath(limine目录, "limine-bios.sys");
    auto UEFI光盘 = buildPath(limine目录, "limine-uefi-cd.bin");
    if (!检查文件(BIOS光盘, "Limine BIOS 光盘引导文件"))
        return 1;
    if (!检查文件(BIOS系统, "Limine BIOS 系统文件"))
        return 1;
    if (!检查文件(UEFI光盘, "Limine UEFI 光盘引导文件"))
        return 1;

    auto xorriso = 找Xorriso();
    if (!检查文件(xorriso, "xorriso"))
        return 1;

    auto 输出目录 = dirName(输出);
    if (输出目录.length > 0 && !exists(输出目录))
        mkdirRecurse(输出目录);

    auto 临时目录 = buildPath(输出目录.length > 0 ? 输出目录 : ".", format("雅言裸机_%08x", uniform(0, uint.max)));
    mkdirRecurse(临时目录);
    子环境 = environment.toAA;
    子环境["TMP"] = 临时目录;
    子环境["TEMP"] = 临时目录;

    auto 程序C = buildPath(临时目录, "程序.c");
    auto 启动S = buildPath(临时目录, "启动.S");
    auto 平台C = buildPath(临时目录, "平台.c");
    auto 链接文件 = buildPath(临时目录, "链接.ld");
    auto 程序O = buildPath(临时目录, "程序.o");
    auto 启动O = buildPath(临时目录, "启动.o");
    auto 平台O = buildPath(临时目录, "平台.o");
    auto 内核 = buildPath(临时目录, "kernel.elf");
    auto 镜像目录 = buildPath(临时目录, "iso");
    auto 引导目录 = buildPath(镜像目录, "boot");
    auto 配置目录 = buildPath(引导目录, "limine");

    write(程序C, C源);
    write(链接文件, 链接内容);

    string 启动编译路径 = 配置.启动文件;
    if (启动编译路径.length == 0)
    {
        write(启动S, 启动内容);
        启动编译路径 = 启动S;
    }
    string 平台编译路径 = 配置.平台文件;
    if (平台编译路径.length == 0)
    {
        write(平台C, 平台内容);
        平台编译路径 = 平台C;
    }

    if (保留C)
    {
        auto 保留路径 = setExtension(输出, "c");
        write(保留路径, C源);
    }

    编译目标 裸机目标 = 解析目标("裸机");
    string[] 通用 = [
        "--target=" ~ 裸机目标.三元组,
        "-march=x86-64",
        "-ffreestanding",
        "-fno-pic",
        "-fno-pie",
        "-mno-red-zone",
        "-mcmodel=kernel",
        "-fno-stack-protector",
        "-fno-asynchronous-unwind-tables",
        "-fno-unwind-tables",
        "-isystem", 头目录,
    ];
    auto 堆兆字节 = 配置.堆兆字节.length > 0 ? 配置.堆兆字节 :
        取环境(["YAYAN_BAREMETAL_HEAP_MB", "雅言裸机堆"]);
    if (堆兆字节.length > 0)
        通用 ~= ["-DYY_BAREMETAL_HEAP_MB=" ~ 堆兆字节];
    // 启动代码把栈设成六十四 KiB，栈保护按剩下的四十八 KiB 计算。
    通用 ~= ["-DYY_STACK_BUDGET_BYTES=49152"];
    string[] 优化 = 模式 == 构建模式.调试 ? ["-g", "-O0"] : ["-O2"];
    auto 平台包含 = 平台编译路径 == 平台C ? [] : ["-I", dirName(平台编译路径)];

    string 命令输出;
    if (!执行命令([编译器实例.路径] ~ 通用 ~ ["-std=c11"] ~ 优化 ~
        (模式 == 构建模式.发布 ? ["-DYY_NDEBUG"] : []) ~ 平台包含 ~
        ["-c", 平台编译路径, "-o", 平台O],
        "编译裸机平台", 命令输出))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }
    if (!执行命令([编译器实例.路径] ~ 通用 ~ ["-std=c11"] ~ 优化 ~
        (模式 == 构建模式.发布 ? ["-DYY_NDEBUG"] : []) ~ ["-c", 程序C, "-o", 程序O],
        "编译雅言程序", 命令输出))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }
    if (!执行命令([编译器实例.路径] ~ 通用 ~
        (启动编译路径 == 启动S ? [] : ["-I", dirName(启动编译路径)]) ~
        ["-c", 启动编译路径, "-o", 启动O],
        "编译裸机启动代码", 命令输出))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }

    string[] 对象 = [启动O, 平台O, 程序O];
    foreach (i, 路径; 配置.C源文件)
    {
        auto 附加对象 = buildPath(临时目录, "附加C" ~ to!string(i) ~ ".o");
        if (!执行命令([编译器实例.路径] ~ 通用 ~ ["-std=c11"] ~ 优化 ~
            (模式 == 构建模式.发布 ? ["-DYY_NDEBUG"] : []) ~
            ["-I", dirName(路径), "-c", 路径, "-o", 附加对象],
            "编译裸机附加 C 源", 命令输出))
        {
            stderr.writeln("保留的中间文件：" ~ 临时目录);
            return 1;
        }
        对象 ~= 附加对象;
    }
    foreach (i, 路径; 配置.汇编源文件)
    {
        auto 附加对象 = buildPath(临时目录, "附加S" ~ to!string(i) ~ ".o");
        if (!执行命令([编译器实例.路径] ~ 通用 ~
            ["-I", dirName(路径), "-c", 路径, "-o", 附加对象],
            "编译裸机附加汇编源", 命令输出))
        {
            stderr.writeln("保留的中间文件：" ~ 临时目录);
            return 1;
        }
        对象 ~= 附加对象;
    }

    if (!执行命令([链接器, "-T", 链接文件, "-o", 内核] ~ 对象 ~
        ["--start-group", 静态库, "--end-group"],
        "链接裸机内核", 命令输出))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }

    auto 内核副本 = setExtension(输出, "elf");
    if (exists(内核副本))
        remove(内核副本);
    copy(内核, 内核副本);

    mkdirRecurse(配置目录);
    copy(内核, buildPath(引导目录, "kernel.elf"));
    write(buildPath(配置目录, "limine.conf"), 引导内容);
    copy(BIOS光盘, buildPath(配置目录, "limine-bios-cd.bin"));
    copy(BIOS系统, buildPath(配置目录, "limine-bios.sys"));
    copy(UEFI光盘, buildPath(配置目录, "limine-uefi-cd.bin"));

    auto 临时镜像 = buildPath(临时目录, "yayan-bare.iso");

    if (!执行命令([xorriso, "-as", "mkisofs",
        "-b", "boot/limine/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        "--efi-boot", "boot/limine/limine-uefi-cd.bin",
        "-efi-boot-part", "--efi-boot-image", "--protective-msdos-label",
        "iso", "-o", "yayan-bare.iso"],
        "打包裸机 ISO", 命令输出, 临时目录))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }

    if (exists(输出))
        remove(输出);
    copy(临时镜像, 输出);

    if (!执行命令([limine, "bios-install", 输出],
        "写入 Limine BIOS 引导", 命令输出))
    {
        stderr.writeln("保留的中间文件：" ~ 临时目录);
        return 1;
    }

    try
        rmdirRecurse(临时目录);
    catch (Exception e)
    {
    }

    writeln("已生成裸机内核：" ~ 内核副本);
    writeln("已生成裸机镜像：" ~ 输出);
    return 0;
}
