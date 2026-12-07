module 基准.主程序;

import std.algorithm : endsWith, sort, startsWith;
import std.array : split;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.file : SpanMode, dirEntries, exists, getcwd, mkdirRecurse, readText, write;
import std.path : baseName, buildPath, dirName, extension, stripExtension;
import std.process : Config, execute;
import std.stdio : stderr, writefln, writeln;
import std.string : splitLines, strip;

version (Windows)
    enum 可执行后缀 = ".exe";
else
    enum 可执行后缀 = "";

struct 样本结果
{
    string 名称;
    double 中位数;
    double 最小;
    double 最大;
}

struct 基线项
{
    double 中位数;
    double 最小;
}

struct 基线数据
{
    double 倍数 = 1.5;
    基线项[string] 样本;
}

int main(string[] 参数)
{
    const 项目根 = getcwd();
    const 编译器 = buildPath(项目根, "构建", "雅言" ~ 可执行后缀);
    const 样本目录 = buildPath(项目根, "基准", "样本");
    const 输出目录 = buildPath(项目根, "构建", "基准");
    string 基线路径 = buildPath(项目根, "基准", "基线.txt");

    int 轮数 = 5;
    double 倍数 = 1.5;
    bool 倍数已指定 = false;
    bool 检查 = false;
    bool 更新 = false;

    for (size_t i = 1; i < 参数.length; i++)
    {
        switch (参数[i])
        {
            case "--轮数":
                if (i + 1 >= 参数.length)
                    return 参数错误("--轮数 需要正整数。");
                轮数 = to!int(参数[++i]);
                if (轮数 < 1)
                    return 参数错误("--轮数 至少为一。");
                break;
            case "--倍数":
                if (i + 1 >= 参数.length)
                    return 参数错误("--倍数 需要正数。");
                倍数 = to!double(参数[++i]);
                if (倍数 <= 0)
                    return 参数错误("--倍数 必须大于零。");
                倍数已指定 = true;
                break;
            case "--基线":
                if (i + 1 >= 参数.length)
                    return 参数错误("--基线 需要文件路径。");
                基线路径 = 参数[++i];
                break;
            case "--检查":
                检查 = true;
                break;
            case "--更新基线":
                更新 = true;
                break;
            default:
                return 参数错误("未知参数：" ~ 参数[i]);
        }
    }

    if (!exists(编译器))
    {
        stderr.writeln("未找到发布版编译器：", 编译器);
        stderr.writeln("先运行 dub build --build=release。");
        return 1;
    }
    if (!exists(样本目录))
    {
        stderr.writeln("未找到基准样本目录：", 样本目录);
        return 1;
    }

    mkdirRecurse(输出目录);
    string[] 源文件;
    foreach (项; dirEntries(样本目录, SpanMode.shallow))
    {
        if (项.isFile && extension(项.name) == ".雅")
            源文件 ~= 项.name;
    }
    源文件.sort;
    if (源文件.length == 0)
    {
        stderr.writeln("基准样本目录中没有 .雅 文件。");
        return 1;
    }

    writeln("样本\t中位数(ms)\t最小(ms)\t最大(ms)");
    样本结果[] 结果表;
    foreach (源; 源文件)
    {
        const 名称 = stripExtension(baseName(源));
        const 可执行 = buildPath(输出目录, 名称 ~ 可执行后缀);
        const 编译 = execute([编译器, "编译", 源, "-o", 可执行, "--发布"],
            null, Config.none, size_t.max, 项目根);
        if (编译.status != 0)
        {
            stderr.writeln("编译基准失败：", 名称);
            stderr.write(编译.output);
            return 1;
        }

        double[] 耗时;
        foreach (轮; 0 .. 轮数 + 1)
        {
            auto 表 = StopWatch(AutoStart.yes);
            const 运行 = execute([可执行], null, Config.none, size_t.max, 项目根);
            表.stop();
            if (运行.status != 0)
            {
                stderr.writeln("运行基准失败：", 名称);
                stderr.write(运行.output);
                return 1;
            }
            if (轮 > 0)
                耗时 ~= to!double(表.peek.total!"msecs");
        }
        耗时.sort;
        const 结果 = 样本结果(名称, 中位数(耗时), 耗时[0], 耗时[$ - 1]);
        结果表 ~= 结果;
        writefln("%s\t%.2f\t%.2f\t%.2f", 结果.名称, 结果.中位数, 结果.最小, 结果.最大);
    }

    if (更新)
    {
        mkdirRecurse(dirName(基线路径));
        写基线(基线路径, 结果表, 倍数);
        writeln("基线已写入：", 基线路径);
    }

    if (检查)
    {
        if (!exists(基线路径))
        {
            stderr.writeln("基线文件不存在：", 基线路径);
            stderr.writeln("先运行 dub run --config=基准 -- --更新基线。");
            return 1;
        }
        auto 基线 = 读基线(基线路径);
        const 实际倍数 = 倍数已指定 ? 倍数 : 基线.倍数;
        return 检查基线(基线, 结果表, 实际倍数) ? 0 : 1;
    }

    return 0;
}

int 参数错误(string 消息)
{
    stderr.writeln(消息);
    return 2;
}

double 中位数(double[] 值)
{
    if (值.length == 0)
        return 0;
    const 中 = 值.length / 2;
    return 值.length % 2 ? 值[中] : (值[中 - 1] + 值[中]) / 2;
}

void 写基线(string 路径, 样本结果[] 结果表, double 倍数)
{
    string 内容 = "倍数\t" ~ 倍数.to!string ~ "\n";
    foreach (项; 结果表)
        内容 ~= 项.名称 ~ "\t" ~ 项.中位数.to!string ~ "\t" ~ 项.最小.to!string ~ "\n";
    write(路径, 内容);
}

基线数据 读基线(string 路径)
{
    基线数据 数据;
    foreach (原始行; readText(路径).splitLines())
    {
        const 行 = 原始行.strip;
        if (行.length == 0 || 行.startsWith("#"))
            continue;
        const 部分 = 行.split("\t");
        if (部分.length < 2)
            continue;
        if (部分[0] == "倍数")
            数据.倍数 = to!double(部分[1]);
        else if (部分.length >= 3)
            数据.样本[部分[0]] = 基线项(to!double(部分[1]), to!double(部分[2]));
    }
    return 数据;
}

bool 检查基线(基线数据 基线, 样本结果[] 结果表, double 倍数)
{
    bool 通过 = true;
    foreach (项; 结果表)
    {
        auto 基线记录 = 项.名称 in 基线.样本;
        if (基线记录 is null)
        {
            stderr.writeln("基线缺少样本：", 项.名称);
            通过 = false;
            continue;
        }
        const 上限 = 基线记录.最小 * 倍数;
        if (项.最小 > 上限)
        {
            stderr.writeln("性能回退：", 项.名称, " 最小值 ",
                项.最小, " ms，上限 ", 上限, " ms。");
            通过 = false;
        }
        else
        {
            writeln("通过：", 项.名称, " 最小值 ", 项.最小,
                " ms，上限 ", 上限, " ms。");
        }
    }
    return 通过;
}
