module 驱动.项目缓存;

import std.algorithm.searching : startsWith;
import std.algorithm.sorting : sort;
import std.digest : toHexString;
import std.digest.sha : SHA256;
import std.file : SpanMode, dirEntries, exists, isDir, isFile, mkdirRecurse, read, readText,
    rmdirRecurse, write;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirSeparator, extension,
    setExtension;
import std.string : strip;

import 公共.版本 : 版本号;
import 公共.目标模型 : 解析目标;
import 后端.接口.编译后端 : 后端标识, 后端标识文本;
import 驱动.查找路径 : 定位平台目录, 定位运行库根;
import 驱动.裸机工具 : 裸机打包工具可用, 裸机镜像配置文本;
import 驱动.项目.布局 : 缓存摘要文件;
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
    auto 构建前缀 = 构建目录.length > 0 ? buildNormalizedPath(构建目录) : "";
    foreach (项; dirEntries(根, SpanMode.depth))
    {
        if (项.isDir)
            continue;
        if (extension(项.name) != ".雅")
            continue;
        auto 路径 = buildNormalizedPath(absolutePath(项.name));
        if (构建前缀.length > 0 && (路径 == 构建前缀 ||
            路径.startsWith(构建前缀 ~ dirSeparator)))
            continue;
        文件 ~= 路径;
    }
}

private void 加入雅言目录摘要(ref SHA256 哈希, string 根, string 标签)
{
    加入文本(哈希, 标签);
    if (!exists(根) || !isDir(根))
        return;
    const 绝对根 = buildNormalizedPath(absolutePath(根));
    string[] 文件;
    foreach (项; dirEntries(根, SpanMode.depth))
    {
        if (项.isDir || extension(项.name) != ".雅")
            continue;
        文件 ~= buildNormalizedPath(absolutePath(项.name));
    }
    文件.sort;
    foreach (路径; 文件)
    {
        auto 相对 = 路径.length > 绝对根.length ? 路径[绝对根.length .. $] : 路径;
        if (相对.length > 0 && (相对[0] == '/' || 相对[0] == '\\'))
            相对 = 相对[1 .. $];
        加入文本(哈希, 相对);
        try
            哈希.put(cast(const(ubyte)[]) read(路径));
        catch (Exception e)
            throw new Exception("无法读取运行库源文件“" ~ 路径 ~ "”：" ~ e.msg);
        哈希.put(cast(const(ubyte)[]) "\n");
    }
}

/// 整包摘要：清单、项目、模块搜索路径、依赖与标准库源码、编译器版本、
/// 构建模式、目标、后端，以及解析出的运行库与平台适配模块源码。
string 项目摘要(项目配置 项目, string 入口, string 输出, string 构建模式 = "标准",
    string[] 搜索目录 = null, string 目标 = "宿主",
    后端标识 后端 = 后端标识.原生)
{
    SHA256 哈希;
    加入文本(哈希, 版本号);
    加入文本(哈希, 构建模式);
    加入文本(哈希, 目标);
    加入文本(哈希, 后端标识文本(后端));
    if (目标 == "裸机")
        加入文本(哈希, 裸机镜像配置文本());
    加入文本(哈希, 项目.清单);
    try
        加入文本(哈希, readText(项目.清单));
    catch (Exception)
    {
    }
    加入文本(哈希, 入口);
    加入文本(哈希, 输出);
    加入文本(哈希, 项目.语言);

    auto 编译目标 = 解析目标(目标);
    const 运行库根 = 定位运行库根();
    const 平台目录 = 定位平台目录(运行库根, 编译目标);
    加入雅言目录摘要(哈希, 运行库根, "运行库");
    加入雅言目录摘要(哈希, 平台目录, "平台");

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

bool 缓存有效(项目配置 项目, string 输出, string 类别, string 摘要,
    string 目标 = "宿主")
{
    auto 文件 = 缓存摘要文件(项目.构建目录, 类别);
    if (!exists(输出) || !exists(文件))
        return false;
    if (目标 == "裸机" && 裸机打包工具可用() &&
        !exists(setExtension(输出, "iso")))
        return false;
    try
        return strip(readText(文件)) == 摘要;
    catch (Exception)
        return false;
}

void 写缓存(项目配置 项目, string 类别, string 摘要)
{
    mkdirRecurse(项目.构建目录);
    write(缓存摘要文件(项目.构建目录, 类别), 摘要 ~ "\n");
}

void 清理项目(项目配置 项目)
{
    if (!exists(项目.构建目录))
        return;
    if (!isDir(项目.构建目录))
        throw new Exception("构建路径不是目录：“" ~ 项目.构建目录 ~ "”。");
    rmdirRecurse(项目.构建目录);
}
