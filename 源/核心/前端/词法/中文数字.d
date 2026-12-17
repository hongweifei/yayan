module 前端.词法.中文数字;

import std.algorithm.searching : countUntil;
import std.conv : to;

/// 判断一个字符是否属于中文数字用字。
bool 是数字汉字(dchar c)
{
    switch (c)
    {
        case '零', '〇', '一', '二', '两', '三', '四', '五', '六', '七', '八', '九',
             '十', '百', '千', '万', '亿':
            return true;
        default:
            return false;
    }
}

private int 数字值(dchar c)
{
    switch (c)
    {
        case '零', '〇': return 0;
        case '一': return 1;
        case '二', '两': return 2;
        case '三': return 3;
        case '四': return 4;
        case '五': return 5;
        case '六': return 6;
        case '七': return 7;
        case '八': return 8;
        case '九': return 9;
        default: return -1;
    }
}

private double 单位值(dchar c)
{
    switch (c)
    {
        case '十': return 10;
        case '百': return 100;
        case '千': return 1000;
        case '万': return 10000;
        case '亿': return 100000000;
        default: return 0;
    }
}

/// 解析中文整数写法，支持“十”“二十三”“一百零五”“二〇二六”等形式。
double 解析整数(dstring 文)
{
    double 总计 = 0;
    double 段 = 0;
    double 当前 = 0;
    bool 见单位 = false;
    string 纯数字;

    foreach (dchar c; 文)
    {
        int d = 数字值(c);
        if (d >= 0)
        {
            当前 = d;
            纯数字 ~= cast(char)('0' + d);
            continue;
        }
        double 单位 = 单位值(c);
        if (单位 == 0)
            throw new Exception("无法识别的数字用字。");
        见单位 = true;
        if (单位 == 10000)
        {
            段 += 当前;
            总计 += 段 * 10000;
            段 = 0;
            当前 = 0;
        }
        else if (单位 == 100000000)
        {
            段 += 当前;
            总计 = (总计 + 段) * 100000000;
            段 = 0;
            当前 = 0;
        }
        else
        {
            if (当前 == 0)
                当前 = 1;
            段 += 当前 * 单位;
            当前 = 0;
        }
    }

    if (!见单位)
    {
        if (纯数字.length == 0)
            throw new Exception("缺少数字。");
        return 纯数字.to!double;
    }
    return 总计 + 段 + 当前;
}

/// 解析只由数字用字组成的整数，保持六十四位精度。
ulong 解析纯整数(dstring 文)
{
    ulong 值;
    if (文.length == 0)
        throw new Exception("缺少数字。");
    foreach (dchar c; 文)
    {
        int d = 数字值(c);
        if (d < 0)
            throw new Exception("数字中含有单位用字。");
        if (值 > (ulong.max - cast(ulong)d) / 10)
            throw new Exception("整数超出六十四位范围。");
        值 = 值 * 10 + cast(ulong)d;
    }
    return 值;
}

/// 解析完整的中文数字写法，允许“点”引出小数部分。
double 解析中文数(string 文)
{
    auto 字 = 文.to!(dstring);
    if (字.length == 0)
        throw new Exception("空的中文数字。");

    auto 位置 = 字.countUntil('点');
    dstring 整数部分 = 位置 < 0 ? 字 : 字[0 .. 位置];
    double 结果 = 解析整数(整数部分);

    if (位置 >= 0)
    {
        double 位 = 0.1;
        foreach (dchar c; 字[位置 + 1 .. $])
        {
            int d = 数字值(c);
            if (d < 0)
                throw new Exception("小数点之后出现非数字用字。");
            结果 += d * 位;
            位 /= 10;
        }
    }
    return 结果;
}
