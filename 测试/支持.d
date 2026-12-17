module 支持;

import core.sync.mutex : Mutex;
import std.algorithm : canFind;
import std.array : join, split;
import std.conv : to;
import std.file : SpanMode, copy, dirEntries, exists, getcwd, mkdirRecurse, readText, remove, rmdirRecurse, write;
import std.path : buildPath, dirName;
import std.process : Config, environment, execute, pipe, spawnProcess, wait;
import std.stdio : File, writeln;
import std.string : replace, splitLines;

version (Windows)
    enum 后缀 = ".exe";
else
    enum 后缀 = "";

__gshared string 共享项目根;
__gshared string 共享雅言;
__gshared string 基础临时;

string 项目根;
string 雅言;
string 临时;

struct 结果
{
    int 码;
    string 输出;
    bool 成功;
    string 源;
    string 可执行;
}

__gshared int 通过;
__gshared int 失败;
private __gshared Mutex 计数锁;
private __gshared uint 输入文件序号;

shared static this()
{
    计数锁 = new Mutex;
}

/// 在工作区内为嵌套的 dub 调用准备临时目录与用户缓存，避免受限环境无法写入系统目录。
private string[string] 构建工具环境()
{
    auto 根 = buildPath(共享项目根, "构建", "测试", "构建工具");
    auto 临时目录 = buildPath(根, "临时");
    auto 缓存目录 = buildPath(根, "缓存");
    mkdirRecurse(临时目录);
    mkdirRecurse(缓存目录);
    string[string] 环境 = environment.toAA;
    环境["TEMP"] = 临时目录;
    环境["TMP"] = 临时目录;
    环境["DUB_HOME"] = 缓存目录;
    return 环境;
}

结果 执行DUB(string[] 参数, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 结果值 = execute(参数, 构建工具环境(), Config.none, size_t.max, 工作目录);
    return 结果(结果值.status, 结果值.output, false, "", "");
}

bool 初始化测试环境()
{
    共享项目根 = getcwd();
    共享雅言 = buildPath(共享项目根, "构建", "雅言" ~ 后缀);
    基础临时 = buildPath(共享项目根, "构建", "测试", "临时");
    mkdirRecurse(buildPath(共享项目根, "构建", "测试"));
    if (基础临时.exists)
    {
        rmdirRecurse(基础临时);
    }
    mkdirRecurse(基础临时);
    准备线程("主");

    auto 构建 = 执行DUB(["dub", "build", "--build=release"], 项目根);
    if (构建.码 != 0)
    {
        writeln("构建雅言失败：", 构建.输出);
        return false;
    }
    return 雅言.exists;
}

/// 每个套件在自己的线程里运行，临时目录按套件分目录，互不覆盖。
void 准备线程(string 套件)
{
    项目根 = 共享项目根;
    雅言 = 共享雅言;
    临时 = buildPath(基础临时, 套件);
    if (!临时.exists)
    {
        mkdirRecurse(临时);
    }
}

void 断言(bool 条件, string 说明)
{
    synchronized (计数锁)
    {
        if (条件)
        {
            ++通过;
        }
        else
        {
            ++失败;
            writeln("失败：", 说明);
        }
    }
}

string[] 行(结果 值)
{
    return 值.输出.splitLines();
}

string 文本(结果 值)
{
    return 值.输出.splitLines().join("\n");
}

结果 执行(string[] 参数, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 结果值 = execute(参数, null, Config.none, size_t.max, 工作目录);
    return 结果(结果值.status, 结果值.output, false, "", "");
}

结果 执行带环境(string[] 参数, string[string] 环境, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 结果值 = execute(参数, 环境, Config.none, size_t.max, 工作目录);
    return 结果(结果值.status, 结果值.output, false, "", "");
}

private string 临时输入输出路径(string 后缀)
{
    uint 序号;
    synchronized (计数锁)
    {
        ++输入文件序号;
        序号 = 输入文件序号;
    }
    return buildPath(临时, "输入输出_" ~ to!string(序号) ~ 后缀);
}

/// 通过真实管道一次写入全部标准输入，再等待子进程并读取标准输出与标准错误。
结果 执行带输入(string[] 参数, string 输入, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 输出路径 = 临时输入输出路径("_输出.txt");
    const 错误路径 = 临时输入输出路径("_错误.txt");
    int 状态;
    try
    {
        auto 输入管道 = pipe();
        auto 输出文件 = File(输出路径, "w");
        auto 错误文件 = File(错误路径, "w");
        auto 进程 = spawnProcess(参数, 输入管道.readEnd, 输出文件, 错误文件,
            null, Config.none, 工作目录);
        输入管道.writeEnd.rawWrite(输入);
        输入管道.writeEnd.flush();
        输入管道.writeEnd.close();
        状态 = wait(进程);
        输出文件.close();
        错误文件.close();
    }
    catch (Exception e)
    {
        return 结果(1, e.msg, false, "", 参数.length > 0 ? 参数[0] : "");
    }
    string 标准输出;
    string 标准错误;
    if (exists(输出路径))
        标准输出 = readText(输出路径);
    if (exists(错误路径))
        标准错误 = readText(错误路径);
    try
    {
        if (exists(输出路径))
            remove(输出路径);
        if (exists(错误路径))
            remove(错误路径);
    }
    catch (Exception)
    {
    }
    return 结果(状态, 标准输出 ~ 标准错误, false, "",
        参数.length > 0 ? 参数[0] : "");
}

void 复制目录(string 源, string 目标)
{
    mkdirRecurse(目标);
    foreach (项; dirEntries(源, SpanMode.depth))
    {
        auto 相对 = 项.name[源.length .. $];
        if (相对.length > 0 && (相对[0] == '/' || 相对[0] == '\\'))
            相对 = 相对[1 .. $];
        auto 目标路径 = buildPath(目标, 相对);
        if (项.isDir)
            mkdirRecurse(目标路径);
        else
        {
            mkdirRecurse(目标路径.dirName);
            copy(项.name, 目标路径);
        }
    }
}

结果 运行程序(string 可执行)
{
    if (!可执行.exists)
    {
        return 结果(127, "找不到可执行文件：" ~ 可执行, false, "", 可执行);
    }
    const 结果值 = execute([可执行], null, Config.none, size_t.max, 项目根);
    return 结果(结果值.status, 结果值.output, false, "", 可执行);
}

结果 运行项目(string 目录, string 命令, string[] 参数 = [])
{
    return 执行([雅言, 命令] ~ 参数, 目录);
}

string 写源(string 名, string 内容, bool 带BOM = false)
{
    const 路径 = buildPath(临时, 名 ~ ".雅");
    write(路径, (带BOM ? "\uFEFF" : "") ~ 内容);
    return 路径;
}

void 写文本(string 路径, string 内容)
{
    const 目录 = 路径.dirName;
    if (!目录.exists)
    {
        mkdirRecurse(目录);
    }
    write(路径, 内容);
}

结果 编译源(string 名, string 内容, bool 带BOM = false, string 语言 = "中文")
{
    const 源 = 写源(名, 内容, 带BOM);
    const 可执行 = buildPath(临时, 名 ~ 后缀);
    auto 参数 = ["编译", 源, "-o", 可执行, "--调试"];
    if (语言 != "中文")
    {
        参数 ~= ["--语言", 语言];
    }
    auto 值 = 执行([雅言] ~ 参数);
    值.源 = 源;
    值.可执行 = 可执行;
    return 值;
}

结果 运行示例(string 名)
{
    const 可执行 = buildPath(项目根, "构建", "测试", 名 ~ 后缀);
    const 源 = buildPath(项目根, "示例", 名 ~ ".雅");
    const 编译 = 执行([雅言, "编译", 源, "-o", 可执行, "--调试"]);
    if (编译.码 != 0)
    {
        return 结果(编译.码, 编译.输出, false, 源, 可执行);
    }
    const 运行 = 运行程序(可执行);
    return 结果(运行.码, 运行.输出, true, 源, 可执行);
}

结果 运行用例(string 名)
{
    const 可执行 = buildPath(项目根, "构建", "测试", "用例_" ~ 名 ~ 后缀);
    const 源 = buildPath(项目根, "测试", "用例", 名 ~ ".雅");
    const 编译 = 执行([雅言, "编译", 源, "-o", 可执行, "--调试"]);
    if (编译.码 != 0)
    {
        return 结果(编译.码, 编译.输出, false, 源, 可执行);
    }
    const 运行 = 运行程序(可执行);
    return 结果(运行.码, 运行.输出, true, 源, 可执行);
}

void 验证输出(string 名, string 源码, string 期望, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    auto 运行 = 运行程序(编译.可执行);
    断言(编译.码 == 0 && 运行.码 == 0 && 文本(运行) == 期望, 说明);
}

void 验证逗号输出(string 名, string 源码, string 期望, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    auto 运行 = 运行程序(编译.可执行);
    断言(编译.码 == 0 && 运行.码 == 0 && 行(运行).join(",") == 期望, 说明);
}

void 验证语言输出(string 名, string 源码, string 语言, string 期望, string 说明)
{
    验证逗号输出(名, 源码, 期望, 说明, 语言);
}

void 验证错误(string 名, string 源码, string 片段, string 说明, string 语言 = "中文")
{
    验证错误(名, 源码, [片段], 说明, 语言);
}

void 验证错误(string 名, string 源码, string[] 片段, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    bool 符合 = 编译.码 == 1;
    foreach (片段文本; 片段)
    {
        符合 = 符合 && 编译.输出.canFind(片段文本);
    }
    断言(符合, 说明);
}

size_t 出现次数(string 源文本, string 子)
{
    return 源文本.split(子).length - 1;
}

string 无换行(string 源文本)
{
    return 源文本.replace("\r", "").replace("\n", "");
}
