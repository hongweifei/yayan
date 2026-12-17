module 测试.公共.运行环境;

import core.sync.mutex : Mutex;
import std.array : join;
import std.conv : to;
import std.file : exists, getcwd, mkdirRecurse, readText, remove, rmdirRecurse;
import std.path : buildPath, dirName;
import std.process : Config, pipe, spawnProcess, wait;
import std.stdio : File, writeln;
import std.string : splitLines;

import 公共.主机平台 : 可执行后缀;
import 公共.外部命令 : 临时目录环境, 运行命令;

enum 后缀 = 可执行后缀();

__gshared string 共享项目根;
__gshared string 共享雅言;
__gshared string 基础临时;

string 项目根;
string 雅言;
string 临时;

private __gshared uint 输入文件序号;
private __gshared Mutex 输入计数锁;

shared static this()
{
    输入计数锁 = new Mutex;
}

struct 结果
{
    int 码;
    string 输出;
    bool 成功;
    string 源;
    string 可执行;
}

/// 在工作区内为嵌套的 dub 调用准备临时目录与用户缓存，避免受限环境无法写入系统目录。
private string[string] 构建工具环境()
{
    auto 根 = buildPath(共享项目根, "构建", "测试", "构建工具");
    auto 临时目录 = buildPath(根, "临时");
    auto 缓存目录 = buildPath(根, "缓存");
    mkdirRecurse(缓存目录);
    auto 环境 = 临时目录环境(临时目录);
    环境["DUB_HOME"] = 缓存目录;
    return 环境;
}

结果 执行DUB(string[] 参数, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 结果值 = 运行命令(参数, 工作目录, 构建工具环境());
    return 结果(结果值.状态, 结果值.输出, false, "", "");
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
    const 结果值 = 运行命令(参数, 工作目录);
    return 结果(结果值.状态, 结果值.输出, false, "", "");
}

结果 执行带环境(string[] 参数, string[string] 环境, string 目录 = "")
{
    const 工作目录 = 目录.length > 0 ? 目录 : 项目根;
    const 结果值 = 运行命令(参数, 工作目录, 环境);
    return 结果(结果值.状态, 结果值.输出, false, "", "");
}

private string 临时输入输出路径(string 后缀)
{
    uint 序号;
    synchronized (输入计数锁)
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

结果 运行程序(string 可执行)
{
    if (!可执行.exists)
    {
        return 结果(127, "找不到可执行文件：" ~ 可执行, false, "", 可执行);
    }
    const 结果值 = 运行命令([可执行], 项目根);
    return 结果(结果值.状态, 结果值.输出, false, "", 可执行);
}
