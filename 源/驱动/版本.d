module 驱动.版本;

import std.array : split;
import std.conv : ConvException, to;
import std.string : replace, strip;

/// 三段的包版本号。
struct 版本号
{
    uint 主;
    uint 次;
    uint 修订;
}

/// 解析“主.次.修订”形式的版本号，允许前置 v。
bool 解析版本号(string 文本, out 版本号 版本)
{
    auto 规范 = 文本.strip;
    if (规范.length == 0)
        return false;
    if (规范[0] == 'v' || 规范[0] == 'V')
        规范 = 规范[1 .. $];
    auto 段 = 规范.split(".");
    if (段.length != 3)
        return false;

    uint[3] 数值;
    foreach (序号, 段文本; 段)
    {
        if (段文本.length == 0)
            return false;
        foreach (字符; 段文本)
        {
            if (字符 < '0' || 字符 > '9')
                return false;
        }
        try
            数值[序号] = 段文本.to!uint;
        catch (ConvException)
            return false;
    }
    版本 = 版本号(数值[0], 数值[1], 数值[2]);
    return true;
}

/// 按主、次、修订依次比较两个版本号。
int 比较版本(版本号 甲, 版本号 乙)
{
    if (甲.主 != 乙.主)
        return 甲.主 < 乙.主 ? -1 : 1;
    if (甲.次 != 乙.次)
        return 甲.次 < 乙.次 ? -1 : 1;
    if (甲.修订 != 乙.修订)
        return 甲.修订 < 乙.修订 ? -1 : 1;
    return 0;
}

private struct 比较项
{
    string 运算;
    版本号 目标;
}

private bool 解析约束(string 约束, out 比较项[] 项, out string 错误)
{
    auto 规范 = 约束.strip;
    if (规范.length == 0 || 规范 == "*")
        return true;

    foreach (片段; 规范.replace(",", " ").split())
    {
        if (片段.length == 0)
            continue;
        string 运算;
        size_t 起点;
        if (片段.length >= 2 && (片段[0 .. 2] == ">=" || 片段[0 .. 2] == "<="))
        {
            运算 = 片段[0 .. 2];
            起点 = 2;
        }
        else if (片段[0] == '>' || 片段[0] == '<' || 片段[0] == '=' ||
                 片段[0] == '^' || 片段[0] == '~')
        {
            运算 = 片段[0 .. 1];
            起点 = 1;
        }
        else
            起点 = 0;

        auto 余下 = 片段[起点 .. $].strip;
        版本号 目标;
        if (!解析版本号(余下, 目标))
        {
            错误 = "版本约束“" ~ 约束 ~ "”中的“" ~ 片段 ~ "”不是有效版本。";
            return false;
        }
        项 ~= 比较项(运算, 目标);
    }
    return true;
}

/// 校验版本约束的写法，不要求实际版本满足约束。
bool 校验版本约束(string 约束, out string 错误)
{
    比较项[] 项;
    return 解析约束(约束, 项, 错误);
}

/// 判断版本是否满足空格或逗号分隔的比较条件。支持 *、精确版本、
/// =、>、>=、<、<=、^ 与 ~。
bool 版本满足(string 约束, string 版本, out string 错误)
{
    版本号 实际;
    if (!解析版本号(版本, 实际))
    {
        错误 = "版本“" ~ 版本 ~ "”不是“主.次.修订”形式。";
        return false;
    }

    比较项[] 项;
    if (!解析约束(约束, 项, 错误))
        return false;

    foreach (项值; 项)
    {
        auto 关系 = 比较版本(实际, 项值.目标);
        bool 满足 = true;
        switch (项值.运算)
        {
            case "": 满足 = 关系 == 0; break;
            case "=": 满足 = 关系 == 0; break;
            case ">": 满足 = 关系 > 0; break;
            case ">=": 满足 = 关系 >= 0; break;
            case "<": 满足 = 关系 < 0; break;
            case "<=": 满足 = 关系 <= 0; break;
            case "^":
                满足 = 关系 >= 0 && 比较版本(实际, 脱字符上限(项值.目标)) < 0;
                break;
            case "~":
                满足 = 关系 >= 0 &&
                    比较版本(实际, 版本号(项值.目标.主, 项值.目标.次 + 1, 0)) < 0;
                break;
            default:
                满足 = false;
                break;
        }
        if (!满足)
        {
            错误 = "版本“" ~ 版本 ~ "”不满足约束“" ~ 约束 ~ "”。";
            return false;
        }
    }
    return true;
}

private 版本号 脱字符上限(版本号 目标)
{
    if (目标.主 > 0)
        return 版本号(目标.主 + 1, 0, 0);
    if (目标.次 > 0)
        return 版本号(0, 目标.次 + 1, 0);
    return 版本号(0, 0, 目标.修订 + 1);
}
