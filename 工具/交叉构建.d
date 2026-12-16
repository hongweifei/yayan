/// 仅用于交叉构建雅言编译器本体。雅言用户程序的交叉编译由自研原生后端完成，
/// 不需要本工具的 zig/LDC；本工具仍需目标平台的 D 运行时与 C 工具链。
module 交叉构建;

import std.algorithm : endsWith, sort;
import std.array : join;
import std.file : SpanMode, dirEntries, exists, isFile, mkdirRecurse, read, readText,
    thisExePath, write;
import std.conv : to;
import std.path : buildPath, dirName, dirSeparator;
import std.process : Config, environment, execute;
import std.stdio : stderr, writeln;
import std.string : replace, split, strip;
import std.zip : ZipArchive;

version (Windows)
{
    enum 可执行后缀 = ".exe";
    enum 是Windows = true;
}
else
{
    enum 可执行后缀 = "";
    enum 是Windows = false;
}

/// 交叉构建编译器本体的一个目标所需参数。
struct 交叉目标
{
    string 名;
    string 三元组;
    /// ldc-build-runtime 的 --targetSystem 值。
    string 目标系统;
    /// CMake 的 CMAKE_SYSTEM_NAME 值。
    string CMake系统;
    /// 链接时附加的库。
    string[] 链接库;
    string 后缀;
}

private 交叉目标[] 目标表 = [
    交叉目标("linux-x86_64", "x86_64-linux-gnu", "Linux;UNIX", "Linux",
        ["-lm", "-lpthread", "-ldl", "-lgcc_s"], ""),
    交叉目标("linux-aarch64", "aarch64-linux-gnu", "Linux;UNIX", "Linux",
        ["-lm", "-lpthread", "-ldl", "-lgcc_s"], ""),
];

/// 找一个已知目标；找不到时列出可用目标。
交叉目标 取目标(string 名)
{
    foreach (目标; 目标表)
    {
        if (目标.名 == 名)
            return 目标;
    }
    string[] 可用;
    foreach (目标; 目标表)
        可用 ~= 目标.名;
    throw new Exception("不支持的交叉目标“" ~ 名 ~ "”。可用目标：" ~ 可用.join("、") ~ "。");
}

/// 命令行选项。
struct 选项
{
    string 目标;
    string ldc;
    string 源码;
    string 运行时;
    string 输出;
}

选项 解析参数(string[] 参数)
{
    选项 选项;
    for (size_t i = 0; i < 参数.length; ++i)
    {
        auto 项 = 参数[i];
        string 值;
        if (i + 1 < 参数.length)
            值 = 参数[i + 1];
        if (项 == "--目标" || 项 == "--target")
        {
            选项.目标 = 值;
            ++i;
        }
        else if (项 == "--ldc")
        {
            选项.ldc = 值;
            ++i;
        }
        else if (项 == "--源码" || 项 == "--source")
        {
            选项.源码 = 值;
            ++i;
        }
        else if (项 == "--运行时" || 项 == "--runtime")
        {
            选项.运行时 = 值;
            ++i;
        }
        else if (项 == "--输出" || 项 == "--output")
        {
            选项.输出 = 值;
            ++i;
        }
        else
            throw new Exception("未知参数“" ~ 项 ~ "”。");
    }
    if (选项.目标.length == 0)
        throw new Exception("请用“--目标”指定交叉目标。");
    return 选项;
}

/// 在 PATH 中查命令；找不到返回空串。
string 查程序(string 名)
{
    auto 路 = environment.get("PATH");
    if (路.length == 0)
        return "";
    version (Windows)
        auto 分隔 = ';';
    else
        auto 分隔 = ':';
    foreach (目录; 路.split(分隔))
    {
        if (目录.length == 0)
            continue;
        auto 候选 = buildPath(目录, 名 ~ 可执行后缀);
        if (exists(候选) && isFile(候选))
            return 候选;
    }
    return "";
}

/// 执行命令，失败时抛出带输出的异常。
string 执行命令(string[] 命令, string 目录, string 说明, string[string] 环境 = null)
{
    auto 结果 = execute(命令, 环境, Config.none, size_t.max, 目录);
    if (结果.status != 0)
        throw new Exception(说明 ~ "：" ~ 结果.output.strip);
    return 结果.output;
}

/// 含空格的路径交给 CMake 会被拆开，Windows 取 8.3 短路径，其他平台原样返回。
string 无空格路径(string 路径)
{
    version (Windows)
    {
        import core.sys.windows.windef : DWORD;
        import core.sys.windows.winbase : GetShortPathNameW;
        wchar[1024] 缓冲;
        auto 长度 = GetShortPathNameW(路径.to!(wchar[]).ptr, 缓冲.ptr, 缓冲.length);
        if (长度 > 0 && 长度 < 缓冲.length)
            return 缓冲[0 .. 长度].to!string;
    }
    return 路径;
}

/// 用 zig 生成目标平台的 C 编译器包装脚本，CMake 通过 CC 调用它。
string 写C包装(string 目录, string 三元组, string zig)
{
    version (Windows)
    {
        auto 路径 = buildPath(目录, "zig-cc.bat");
        write(路径, "@echo off\r\n\"" ~ zig ~ "\" cc -target " ~ 三元组 ~ " %*\r\n");
        return 路径;
    }
    else
    {
        import std.file : setAttributes;
        auto 路径 = buildPath(目录, "zig-cc.sh");
        write(路径, "#!/bin/sh\nexec \"" ~ zig ~ "\" cc -target " ~ 三元组 ~ " \"$@\"\n");
        setAttributes(路径, 0x1ED); // 0755
        return 路径;
    }
}

/// 下载并解压 LDC 源码，用于构建目标平台的运行时。
string 准备源码(string 目录, string 版本)
{
    auto 压缩包 = buildPath(目录, "ldc-src.zip");
    auto 解压目录 = buildPath(目录, "源码");
    auto 源码根 = buildPath(解压目录, "ldc-" ~ 版本 ~ "-src");
    if (exists(源码根))
        return 源码根;
    mkdirRecurse(目录);
    auto curl = 查程序("curl");
    if (curl.length == 0)
        throw new Exception("下载 LDC 源码需要 curl；也可以手动解压后传给“--源码”。");
    auto 地址 = "https://github.com/ldc-developers/ldc/releases/download/v" ~ 版本 ~
        "/ldc-" ~ 版本 ~ "-src.zip";
    string[] 下载 = [curl, "-L"];
    version (Windows)
        下载 ~= "--ssl-no-revoke"; // schannel 默认吊销检查在部分网络下失败
    下载 ~= ["-o", 压缩包, 地址];
    执行命令(下载, 目录, "下载 LDC 源码失败");
    auto 压缩 = new ZipArchive(read(压缩包));
    foreach (条目; 压缩.directory)
    {
        if (条目.name.endsWith("/"))
            continue;
        auto 目标 = buildPath(解压目录, 条目.name.split("/").join(dirSeparator));
        mkdirRecurse(dirName(目标));
        write(目标, 压缩.expand(条目));
    }
    return 源码根;
}

/// 读取 LDC 版本号，用于挑选源码版本。
string 读LDC版本(string ldc)
{
    auto 输出 = 执行命令([ldc, "--version"], null, "无法读取 LDC 版本");
    auto 匹配 = 输出.split("(");
    if (匹配.length < 2)
        throw new Exception("无法识别 LDC 版本输出。");
    auto 段 = 匹配[1].split(")");
    return 段[0];
}

/// 编译全部编译器源文件为目标平台的目标文件。
void 编译目标文件(string 根, 交叉目标 目标, string ldc, string 输出目录)
{
    string[] 源文件;
    foreach (条目; dirEntries(buildPath(根, "源"), SpanMode.depth))
    {
        if (!条目.isDir && 条目.name.endsWith(".d"))
            源文件 ~= 条目.name;
    }
    源文件.sort;
    mkdirRecurse(输出目录);
    string[] 命令 = [ldc, "-mtriple=" ~ 目标.三元组, "-O2", "-release", "-oq", "-c"];
    命令 ~= 源文件;
    命令 ~= ["-I" ~ buildPath(根, "源"), "-od=" ~ 输出目录];
    执行命令(命令, 根, "编译目标文件失败");
}

/// 收集目标文件。
string[] 收集目标文件(string 目录)
{
    string[] 文件;
    foreach (条目; dirEntries(目录, SpanMode.depth))
    {
        if (!条目.isDir && 条目.name.endsWith(".o"))
            文件 ~= 条目.name;
    }
    文件.sort;
    return 文件;
}

/// 系统临时目录权限受限时，子进程的临时文件改写到工作区。
void 系统临时(ref string[string] 环境, string 工作区)
{
    auto 目录 = buildPath(工作区, "临时");
    mkdirRecurse(目录);
    环境["TEMP"] = 目录;
    环境["TMP"] = 目录;
}

/// zig 默认把缓存写到用户目录，统一下放到工作区，避免权限问题。
void Zig缓存(ref string[string] 环境, string 工作区)
{
    if (("ZIG_LOCAL_CACHE_DIR" in 环境) is null)
        环境["ZIG_LOCAL_CACHE_DIR"] = buildPath(工作区, "zig-缓存");
    if (("ZIG_GLOBAL_CACHE_DIR" in 环境) is null)
        环境["ZIG_GLOBAL_CACHE_DIR"] = buildPath(工作区, "zig-全局缓存");
}

int main(string[] 参数)
{
    try
    {
        auto 选项 = 解析参数(参数[1 .. $]);
        auto 根 = dirName(dirName(thisExePath.dirName));
        auto 目标 = 取目标(选项.目标);

        auto ldc = 选项.ldc.length > 0 ? 选项.ldc : 查程序("ldc2");
        if (ldc.length == 0)
            throw new Exception("找不到 ldc2；用“--ldc”指定，或把 LDC 的 bin 加到 PATH。");
        auto zig = 查程序("zig");
        if (zig.length == 0)
            throw new Exception("交叉构建需要 zig；把 zig 加到 PATH。");

        auto 工作区 = buildPath(根, "构建", "交叉", 目标.名);
        mkdirRecurse(工作区);
        auto 版本 = 读LDC版本(ldc);
        auto 源码 = 选项.源码.length > 0 ? 选项.源码 : 准备源码(工作区, 版本);
        auto 运行时 = 选项.运行时.length > 0 ? 选项.运行时 : buildPath(工作区, "运行时");
        auto 运行时库 = buildPath(运行时, "lib");

        if (!exists(buildPath(运行时库, "libphobos2-ldc.a")))
        {
            writeln("构建目标平台的 D 运行时：", 目标.名);
            auto 包装 = 写C包装(工作区, 目标.三元组, zig);
            string[string] 环境 = environment.toAA;
            环境["CC"] = 包装;
            Zig缓存(环境, 工作区);
            系统临时(环境, 工作区);
            auto 构建器 = buildPath(dirName(ldc), "ldc-build-runtime" ~ 可执行后缀);
            if (!exists(构建器))
                throw new Exception("找不到 ldc-build-runtime：" ~ 构建器);
            执行命令([构建器, "--ldc", 无空格路径(ldc), "--ninja",
                "--buildDir", 运行时, "--ldcSrcDir", 源码,
                "--dFlags=-mtriple=" ~ 目标.三元组,
                "--targetSystem=" ~ 目标.目标系统,
                "CMAKE_SYSTEM_NAME=" ~ 目标.CMake系统,
                "CMAKE_C_COMPILER_WORKS=True", "BUILD_SHARED_LIBS=OFF"],
                工作区, "构建目标平台运行时失败", 环境);
        }

        writeln("编译编译器本体：", 目标.名);
        auto 对象目录 = buildPath(工作区, "目标文件");
        编译目标文件(根, 目标, ldc, 对象目录);

        auto 输出 = 选项.输出.length > 0 ? 选项.输出 :
            buildPath(根, "构建", "交叉", "雅言-" ~ 目标.名 ~ 目标.后缀);
        writeln("链接：", 输出);
        string[] 链接命令 = [zig, "cc", "-target", 目标.三元组];
        链接命令 ~= 收集目标文件(对象目录);
        链接命令 ~= [buildPath(运行时库, "libphobos2-ldc.a"),
            buildPath(运行时库, "libdruntime-ldc.a"), "-o", 输出];
        链接命令 ~= 目标.链接库;
        string[string] 链接环境 = environment.toAA;
        Zig缓存(链接环境, 工作区);
        系统临时(链接环境, 工作区);
        执行命令(链接命令, 根, "链接失败", 链接环境);

        writeln("交叉编译器：", 输出);
        return 0;
    }
    catch (Exception e)
    {
        stderr.writeln(e.msg);
        return 1;
    }
}
