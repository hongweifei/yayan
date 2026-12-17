module 驱动.裸机运行;

import std.array : join;
import std.file : copy, exists, isFile, mkdirRecurse, remove, rmdirRecurse, write;
import std.format : format;
import std.path : baseName, buildPath, dirName, extension;
import std.process : Config, spawnProcess, wait;
import std.random : uniform;
import std.stdio : File, stderr, stdin, stdout, writeln;
import std.string : toLower;

import core.thread : Thread;
import core.time : msecs;

import 公共.外部命令 : 临时目录环境, 运行命令;
import 驱动.裸机工具 : 裸机环境, 裸机Limine可执行, 裸机QEMU路径, 裸机Xorriso路径,
    裸机引导配置文本, 裸机打包工具缺失;

private bool 执行外部命令(string[] 命令, string 说明, out string 输出,
    string 工作目录 = null, string[string] 环境 = null)
{
    auto 结果 = 运行命令(命令, 工作目录, 环境);
    输出 = 结果.输出;
    if (结果.状态 != 0)
    {
        stderr.writeln(说明 ~ "失败：");
        if (输出.length > 0)
            stderr.write(输出);
        return false;
    }
    return true;
}

private void 删除临时目录(string 目录)
{
    if (!exists(目录))
        return;
    foreach (尝试; 0 .. 20)
    {
        try
        {
            rmdirRecurse(目录);
            if (!exists(目录))
                return;
        }
        catch (Exception)
        {
        }
        Thread.sleep(50.msecs);
    }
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
        File(路径, "w").close();
    catch (Exception)
    {
    }
}

private int 裸机退出码(int qemu状态)
{
    const 基数 = 0x21;
    if (qemu状态 >= 基数 && qemu状态 <= 基数 + 30 && (qemu状态 - 基数) % 2 == 0)
        return (qemu状态 - 基数) / 2;
    return qemu状态 == 0 ? 1 : qemu状态;
}

/// 把原生裸机 ELF 包装为可由 Limine 引导的混合 ISO。成功返回 0。
int 包装裸机镜像(string 内核elf, string 输出iso)
{
    if (!exists(内核elf))
    {
        stderr.writeln("找不到裸机内核：" ~ 内核elf);
        return 1;
    }
    auto 缺失 = 裸机打包工具缺失();
    if (缺失.length > 0)
    {
        stderr.writeln("无法打包裸机镜像，缺少" ~ 缺失.join("、") ~ "。");
        return 1;
    }

    auto 输出目录 = dirName(输出iso);
    try
    {
        if (输出目录.length > 0 && !exists(输出目录))
            mkdirRecurse(输出目录);
    }
    catch (Exception e)
    {
        stderr.writeln("无法创建裸机镜像输出目录“" ~ 输出目录 ~ "”：" ~ e.msg);
        return 1;
    }
    auto 临时根 = 输出目录.length > 0 ? 输出目录 : ".";
    auto 临时目录 = buildPath(临时根, format("雅言裸机_%08x", uniform(0, uint.max)));
    try
        mkdirRecurse(临时目录);
    catch (Exception e)
    {
        stderr.writeln("无法创建裸机临时目录“" ~ 临时目录 ~ "”：" ~ e.msg);
        return 1;
    }
    scope (exit)
        删除临时目录(临时目录);

    auto 镜像目录 = buildPath(临时目录, "iso");
    auto 引导目录 = buildPath(镜像目录, "boot");
    auto 配置目录 = buildPath(引导目录, "limine");
    try
    {
        mkdirRecurse(配置目录);
        copy(内核elf, buildPath(引导目录, "kernel.elf"));
        write(buildPath(配置目录, "limine.conf"), 裸机引导配置文本());
        auto limine = 裸机Limine可执行();
        auto limine目录 = dirName(limine);
        copy(buildPath(limine目录, "limine-bios-cd.bin"),
            buildPath(配置目录, "limine-bios-cd.bin"));
        copy(buildPath(limine目录, "limine-bios.sys"),
            buildPath(配置目录, "limine-bios.sys"));
        copy(buildPath(limine目录, "limine-uefi-cd.bin"),
            buildPath(配置目录, "limine-uefi-cd.bin"));
    }
    catch (Exception e)
    {
        stderr.writeln("准备裸机镜像文件失败：" ~ e.msg);
        return 1;
    }

    auto 子环境 = 临时目录环境(临时目录);
    string 命令输出;
    auto xorriso = 裸机Xorriso路径();
    if (!执行外部命令([xorriso, "-as", "mkisofs",
        "-b", "boot/limine/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        "--efi-boot", "boot/limine/limine-uefi-cd.bin",
        "-efi-boot-part", "--efi-boot-image", "--protective-msdos-label",
        "iso", "-o", "yayan-bare.iso"],
        "打包裸机 ISO", 命令输出, 临时目录, 子环境))
        return 1;

    auto 临时镜像 = buildPath(临时目录, "yayan-bare.iso");
    try
    {
        if (exists(输出iso))
            remove(输出iso);
        copy(临时镜像, 输出iso);
    }
    catch (Exception e)
    {
        stderr.writeln("无法写入裸机镜像“" ~ 输出iso ~ "”：" ~ e.msg);
        return 1;
    }

    auto limine = 裸机Limine可执行();
    if (!执行外部命令([limine, "bios-install", 输出iso],
        "写入 Limine BIOS 引导", 命令输出, null, 子环境))
        return 1;
    return 0;
}

/// 启动 QEMU 并转发串口输出。参数可为裸机 ELF（自动临时打包）或 ISO 镜像。
int 运行裸机(string 路径)
{
    if (!exists(路径) || !isFile(路径))
    {
        stderr.writeln("找不到裸机镜像或内核：" ~ 路径);
        return 1;
    }
    auto qemu = 裸机QEMU路径();
    if (!isFile(qemu))
    {
        stderr.writeln("找不到 QEMU（qemu-system-x86_64），请安装或设置环境变量“雅言QEMU”。");
        return 1;
    }

    string 临时根目录;
    string iso路径 = 路径;
    if (extension(路径).toLower == ".elf")
    {
        auto 缺失 = 裸机打包工具缺失();
        if (缺失.length > 0)
        {
            stderr.writeln("无法运行裸机程序，缺少" ~ 缺失.join("、") ~ "。");
            return 1;
        }
        auto 父目录 = dirName(路径);
        if (父目录.length == 0)
            父目录 = ".";
        try
        {
            临时根目录 = buildPath(父目录, format("雅言裸机运行_%08x", uniform(0, uint.max)));
            mkdirRecurse(临时根目录);
        }
        catch (Exception e)
        {
            stderr.writeln("无法创建裸机临时目录：“" ~ e.msg ~ "”。");
            return 1;
        }
        scope (exit)
            删除临时目录(临时根目录);
        iso路径 = buildPath(临时根目录, "yayan-bare.iso");
        if (包装裸机镜像(路径, iso路径) != 0)
            return 1;
    }

    auto 镜像目录 = dirName(iso路径);
    if (镜像目录.length == 0)
        镜像目录 = ".";
    auto 临时镜像 = buildPath(镜像目录, format(".yayan-qemu-%08x.iso", uniform(0, uint.max)));
    try
    {
        if (exists(临时镜像))
            remove(临时镜像);
        copy(iso路径, 临时镜像);
    }
    catch (Exception e)
    {
        stderr.writeln("无法准备 QEMU 镜像：" ~ e.msg);
        return 1;
    }
    scope (exit)
    {
        if (!删除临时文件(临时镜像))
            清空临时文件(临时镜像);
    }

    auto 内存 = 裸机环境(["YAYAN_QEMU_MEMORY", "雅言QEMU内存"]);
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
        auto 进程 = spawnProcess(命令, stdin, stdout, stderr, null, Config.none, 镜像目录);
        return 裸机退出码(wait(进程));
    }
    catch (Exception e)
    {
        throw new Exception("无法运行 QEMU：" ~ e.msg);
    }
}
