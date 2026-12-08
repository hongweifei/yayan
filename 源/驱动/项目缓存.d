module 驱动.项目缓存;

import std.algorithm.searching : startsWith;
import std.algorithm.sorting : sort;
import std.digest : toHexString;
import std.digest.sha : SHA256;
import std.file : SpanMode, dirEntries, exists, isDir, isFile, mkdirRecurse, read, readText,
    rmdirRecurse, write;
import std.path : absolutePath, buildNormalizedPath, buildPath, extension, setExtension;
import std.string : strip;

import 驱动.平台 : 路径分隔符;
import 驱动.命令行 : 版本号;
import 驱动.工具链 : 找C编译器;
import 驱动.项目模型 : 项目配置;

private void 加入文本(ref SHA256 哈希, string 文本)
{
    哈希.put(cast(const(ubyte)[]) 文本);
    哈希.put(cast(const(ubyte)[]) "\n");
}

private void 收集雅言文件(string 根, string 构建目录, ref string[] 文件)
{
    if (!exists(根) || !isDir(根))
        return;
    auto 构建前缀 = 构建目录 ~ 路径分隔符();
    foreach (项; dirEntries(根, SpanMode.depth))
    {
        if (项.isDir)
            continue;
        if (extension(项.name) != ".雅")
            continue;
        auto 路径 = buildNormalizedPath(absolutePath(项.name));
        if (构建目录.length > 0 && 路径.startsWith(构建前缀))
            continue;
        文件 ~= 路径;
    }
}

/// 整包摘要：清单、项目、模块搜索路径、依赖与标准库中的源文件、编译器版本、
/// C 编译器路径、构建模式、目标与目标专用配置。
string 项目摘要(项目配置 项目, string 入口, string 输出, string 构建模式 = "标准",
    string[] 搜索目录 = null, string 目标 = "宿主", string 附加配置 = "")
{
    SHA256 哈希;
    加入文本(哈希, 版本号);
    加入文本(哈希, 构建模式);
    加入文本(哈希, 目标);
    if (附加配置.length > 0)
        加入文本(哈希, 附加配置);
    加入文本(哈希, 项目.清单);
    try
        加入文本(哈希, readText(项目.清单));
    catch (Exception)
    {
    }
    加入文本(哈希, 入口);
    加入文本(哈希, 输出);
    加入文本(哈希, 项目.语言);
    加入文本(哈希, 找C编译器().路径);
    foreach (路径; 项目.模块路径)
        加入文本(哈希, 路径);
    auto 依赖名 = 项目.依赖表.keys;
    依赖名.sort;
    foreach (名; 依赖名)
    {
        auto 包 = 项目.依赖表[名];
        加入文本(哈希, 名);
        加入文本(哈希, 包.版本);
        加入文本(哈希, 包.根目录);
        加入文本(哈希, 包.清单);
        foreach (路径; 包.模块路径)
            加入文本(哈希, 路径);
        if (包.清单.length > 0 && exists(包.清单) && isFile(包.清单))
        {
            try
                加入文本(哈希, readText(包.清单));
            catch (Exception e)
                throw new Exception("无法读取依赖清单“" ~ 包.清单 ~ "”：" ~ e.msg);
        }
    }

    string[] 文件;
    收集雅言文件(项目.根目录, 项目.构建目录, 文件);
    foreach (路径; 搜索目录)
        收集雅言文件(路径, 项目.构建目录, 文件);
    foreach (名; 依赖名)
    {
        收集雅言文件(项目.依赖表[名].根目录, 项目.构建目录, 文件);
        foreach (路径; 项目.依赖表[名].模块路径)
            收集雅言文件(路径, 项目.构建目录, 文件);
    }
    文件.sort;
    string 上一项;
    foreach (文件路径; 文件)
    {
        if (文件路径 == 上一项)
            continue;
        上一项 = 文件路径;
        加入文本(哈希, 文件路径);
        try
        {
            哈希.put(cast(const(ubyte)[]) read(文件路径));
            哈希.put(cast(const(ubyte)[]) "\n");
        }
        catch (Exception e)
            throw new Exception("无法读取项目源文件“" ~ 文件路径 ~ "”：" ~ e.msg);
    }
    return toHexString(哈希.finish()).idup;
}

private string 缓存文件(项目配置 项目, string 类别)
{
    return buildPath(项目.构建目录, "." ~ 类别 ~ "摘要");
}

bool 缓存有效(项目配置 项目, string 输出, string 类别, string 摘要,
    string 目标 = "宿主")
{
    auto 文件 = 缓存文件(项目, 类别);
    if (!exists(输出) || !exists(文件))
        return false;
    if (目标 == "裸机" && !exists(setExtension(输出, "elf")))
        return false;
    try
        return strip(readText(文件)) == 摘要;
    catch (Exception)
        return false;
}

void 写缓存(项目配置 项目, string 类别, string 摘要)
{
    mkdirRecurse(项目.构建目录);
    write(缓存文件(项目, 类别), 摘要 ~ "\n");
}

void 清理项目(项目配置 项目)
{
    if (!exists(项目.构建目录))
        return;
    if (!isDir(项目.构建目录))
        throw new Exception("构建路径不是目录：“" ~ 项目.构建目录 ~ "”。");
    rmdirRecurse(项目.构建目录);
}
