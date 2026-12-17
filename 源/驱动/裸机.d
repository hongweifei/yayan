module 驱动.裸机;

import std.algorithm : splitter;
import std.array : join;
import std.file : copy, exists, isFile, mkdirRecurse, read, remove, rmdirRecurse, write;
import std.format : format;
import std.path : baseName, buildPath, dirName, extension;
import std.process : Config, environment, execute, spawnProcess, wait;
import std.random : uniform;
import std.stdio : File, stderr, stdin, stdout, writeln;
import std.string : strip, toLower;

import core.thread : Thread;
import core.time : msecs;

import 驱动.平台 : 可执行后缀;

version (Windows)
    enum char 路径分隔 = ';';
else
    enum char 路径分隔 = ':';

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

private bool 是文件(string 路径)
{
    return 路径.length > 0 && exists(路径) && isFile(路径);
}

private string 查找程序(string 名)
{
    auto 路 = environment.get("PATH");
    if (路.length == 0)
        return "";
    auto 文件名 = 名 ~ 可执行后缀();
    foreach (目录; 路.splitter(路径分隔))
    {
        auto 当前 = 目录;
        if (当前.length >= 2 && 当前[0] == '"' && 当前[$ - 1] == '"')
            当前 = 当前[1 .. $ - 1];
        if (当前.length == 0)
            continue;
        auto 候选 = buildPath(当前, 文件名);
        if (是文件(候选))
            return 候选;
    }
    return "";
}

/// 定位 Limine 工具可执行文件。环境变量优先于默认目录与 PATH。
string 裸机Limine可执行()
{
    auto 指定 = 取环境(["YAYAN_LIMINE", "雅言LIMINE"]);
    if (指定.length > 0)
    {
        if (是文件(指定))
            return 指定;
        return buildPath(指定, "limine" ~ 可执行后缀());
    }
    auto 默认目录 = 默认Limine目录();
    auto 默认程序 = buildPath(默认目录, "limine" ~ 可执行后缀());
    if (是文件(默认程序))
        return 默认程序;
    auto 路径程序 = 查找程序("limine");
    return 路径程序.length > 0 ? 路径程序 : 默认程序;
}

/// 定位 xorriso；环境变量指定优先，其次 PATH 与平台默认路径。
string 裸机Xorriso路径()
{
    auto 指定 = 取环境(["YAYAN_XORRISO", "雅言XORRISO"]);
    if (指定.length > 0)
        return 指定;
    auto 程序 = 查找程序("xorriso");
    if (程序.length > 0)
        return 程序;
    return 默认Xorriso();
}

/// 定位 qemu-system-x86_64；环境变量指定优先，其次 PATH 与平台默认路径。
string 裸机QEMU路径()
{
    auto 指定 = 取环境(["YAYAN_QEMU", "雅言QEMU"]);
    if (指定.length > 0)
        return 指定;
    auto 程序 = 查找程序("qemu-system-x86_64");
    if (程序.length > 0)
        return 程序;
    version (Windows)
    {
        auto 已知 = `C:\Program Files\qemu\qemu-system-x86_64.exe`;
        if (是文件(已知))
            return 已知;
    }
    return "";
}

/// 列出裸机镜像打包所需的缺失工具或引导资源，均可用时返回空表。
string[] 裸机打包工具缺失()
{
    string[] 缺失;
    auto limine = 裸机Limine可执行();
    if (!是文件(limine))
        缺失 ~= "Limine 工具（" ~ limine ~ "）";
    else
    {
        auto 目录 = dirName(limine);
        foreach (项; [
            ["limine-bios-cd.bin", "Limine BIOS 光盘引导文件"],
            ["limine-bios.sys", "Limine BIOS 系统文件"],
            ["limine-uefi-cd.bin", "Limine UEFI 光盘引导文件"],
        ])
        {
            auto 路径 = buildPath(目录, 项[0]);
            if (!是文件(路径))
                缺失 ~= 项[1] ~ "（" ~ 路径 ~ "）";
        }
    }
    auto xorriso = 裸机Xorriso路径();
    if (!是文件(xorriso))
        缺失 ~= "xorriso（" ~ xorriso ~ "）";
    return 缺失;
}

bool 裸机Limine可用()
{
    auto limine = 裸机Limine可执行();
    if (!是文件(limine))
        return false;
    auto 目录 = dirName(limine);
    foreach (名称; ["limine-bios-cd.bin", "limine-bios.sys", "limine-uefi-cd.bin"])
    {
        if (!是文件(buildPath(目录, 名称)))
            return false;
    }
    return true;
}

bool 裸机Xorriso可用()
{
    return 是文件(裸机Xorriso路径());
}

bool 裸机打包工具可用()
{
    return 裸机Limine可用() && 裸机Xorriso可用();
}

bool 裸机QEMU可用()
{
    return 是文件(裸机QEMU路径());
}

bool 裸机运行工具可用()
{
    return 裸机打包工具可用() && 裸机QEMU可用();
}

/// 供写入 ISO 的 Limine 引导配置文本。原生 ELF 入口桩自行设置栈。
string 裸机引导配置文本()
{
    return "timeout: 0\nserial: yes\n\n/雅言裸机\n    protocol: limine\n" ~
        "    kernel_path: boot():/boot/kernel.elf\n";
}

/// 影响裸机镜像打包的稳定配置文本，包含引导配置与工具路径、可用性。
string 裸机镜像配置文本()
{
    auto limine = 裸机Limine可执行();
    auto xorriso = 裸机Xorriso路径();
    auto 文本 = 裸机引导配置文本();
    文本 ~= "\nlimine=" ~ limine ~ "\nlimine可用=" ~ (是文件(limine) ? "是" : "否");
    auto limine目录 = dirName(limine);
    foreach (项; [
        ["limine-bios-cd.bin", "BIOS光盘"],
        ["limine-bios.sys", "BIOS系统"],
        ["limine-uefi-cd.bin", "UEFI光盘"],
    ])
    {
        auto 路径 = buildPath(limine目录, 项[0]);
        文本 ~= "\n" ~ 项[1] ~ "=" ~ 路径 ~ "\n" ~ 项[1] ~ "可用=" ~
            (是文件(路径) ? "是" : "否");
    }
    文本 ~= "\nxorriso=" ~ xorriso ~ "\nxorriso可用=" ~ (是文件(xorriso) ? "是" : "否");
    return 文本;
}

private bool 执行外部命令(string[] 命令, string 说明, out string 输出,
    string 工作目录 = null, string[string] 环境 = null)
{
    try
    {
        auto 结果 = execute(命令, 环境, Config.none, ulong.max, 工作目录);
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
    if (!是文件(内核elf))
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

    string[string] 子环境 = environment.toAA;
    子环境["TMP"] = 临时目录;
    子环境["TEMP"] = 临时目录;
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
    if (!是文件(qemu))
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
        auto 进程 = spawnProcess(命令, stdin, stdout, stderr, null, Config.none, 镜像目录);
        return 裸机退出码(wait(进程));
    }
    catch (Exception e)
    {
        throw new Exception("无法运行 QEMU：" ~ e.msg);
    }
}
