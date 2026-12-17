module 驱动.裸机工具;

import std.array : join;
import std.path : buildPath, dirName;
import std.process : environment;

import 公共.主机平台 : 可执行后缀, 查找程序, 是文件;

/// 读取第一个非空环境变量。
string 裸机环境(string[] 名称)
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

/// 定位 Limine 工具可执行文件。环境变量优先于默认目录与 PATH。
string 裸机Limine可执行()
{
    auto 指定 = 裸机环境(["YAYAN_LIMINE", "雅言LIMINE"]);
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
    auto 指定 = 裸机环境(["YAYAN_XORRISO", "雅言XORRISO"]);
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
    auto 指定 = 裸机环境(["YAYAN_QEMU", "雅言QEMU"]);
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
