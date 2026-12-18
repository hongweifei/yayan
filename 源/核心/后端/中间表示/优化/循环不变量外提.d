module 后端.中间表示.优化.循环不变量外提;

import std.algorithm.sorting : sort;

import 后端.中间表示.基础 : 槽位号, 标号号, 无槽位, 无标号;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 构建控制流图, 被取地址槽;
import 后端.中间表示.分析.活跃性 : 活跃性结果, 分析活跃性;
import 后端.中间表示.分析.支配关系 : 支配关系结果, 块支配;
import 后端.中间表示.分析.循环 : 自然循环, 循环分析结果, 分析自然循环;
import 后端.中间表示.优化.运算性质 : 是纯运算候选;
import 后端.中间表示.优化.工具 : 标号分配器, 同步指令映射;

private bool 块落到下一块(const ref 指令 末条)
{
    if (末条.操作 == 操作码.跳转)
        return false;
    return !取操作码模式(末条.操作).是否终止;
}

/// 判断循环是否满足安全外提前提：头块带标号且非入口块、全部循环块位于根序言之后
/// 且可达、外部边只进入头块、存在外部前驱，并且循环内的落空前驱不会落入新前驱。
/// 不满足时跳过该循环而不添加投机指令。
private bool 可建立安全前驱(const ref 中间函数 函数, const ref 控制流图 控制流,
    const ref 自然循环 循环, out uint 头块)
{
    头块 = 循环.头块;
    if (头块 >= 控制流.块.length || 循环.体块.length == 0)
        return false;
    if (头块 == 控制流.入口块 || !控制流.块[头块].可达)
        return false;
    if (控制流.块[头块].标号 == 无标号)
        return false;
    const auto 头起始 = 控制流.块[头块].起始;
    if (头起始 >= 函数.指令表.length ||
        函数.指令表[头起始].操作 != 操作码.标号 ||
        函数.指令表[头起始].目标标号 != 控制流.块[头块].标号)
        return false;
    if (头起始 < 函数.根序言长度)
        return false;

    foreach (b; 循环.体块)
    {
        if (b >= 控制流.块.length || !控制流.块[b].可达)
            return false;
        if (控制流.块[b].起始 < 函数.根序言长度)
            return false;
        if (控制流.块[b].结束 > 函数.指令表.length)
            return false;
    }

    // 外部边只允许进入循环头；非头块被外部块指向时无法用单一前驱覆盖。
    foreach (b; 循环.体块)
    {
        foreach (前驱; 控制流.块[b].前驱)
        {
            if (前驱 >= 控制流.块.length)
                continue;
            if (!循环.体集合[前驱] && b != 头块)
                return false;
        }
    }
    if (循环.外部前驱.length == 0)
        return false;

    // 物理前一循环块若落空进入循环头，则插入在头标号前的前驱会被回边执行。
    if (头块 > 0)
    {
        const auto 前块索引 = 头块 - 1;
        const ref 前块 = 控制流.块[前块索引];
        if (前块.结束 == 头起始 && 前块.结束 > 前块.起始 &&
            循环.体集合[前块索引])
        {
            if (块落到下一块(函数.指令表[前块.结束 - 1]))
                return false;
        }
    }
    return true;
}

/// 判断操作数槽位在循环前驱位置是否已经定义：函数参数或存在支配循环头的外部定义。
private bool 操作数在循环前可用(const ref 中间函数 函数,
    const ref 控制流图 控制流, const ref 支配关系结果 支配,
    const ref 自然循环 循环, uint 槽, uint 头块)
{
    foreach (参数; 函数.参数槽位)
    {
        if (参数 == 槽)
            return true;
    }
    foreach (j, 条; 函数.指令表)
    {
        const auto 模式 = 取操作码模式(条.操作);
        if (!模式.写结果槽位 || 条.结果槽位 != 槽)
            continue;
        if (j >= 控制流.指令块.length)
            continue;
        const auto 定义块 = 控制流.指令块[j];
        if (定义块 >= 控制流.块.length || !控制流.块[定义块].可达)
            continue;
        if (循环.体集合[定义块])
            continue;
        if (块支配(支配, 定义块, 头块))
            return true;
    }
    return false;
}

private void 加入出口(ref uint[] 出口列表, uint 块)
{
    foreach (项; 出口列表)
    {
        if (项 == 块)
            return;
    }
    出口列表 ~= 块;
}

/// 在给定循环中选择可外提且安全的纯运算指令。
/// 要求操作数在循环内不被定义且在循环前可用、槽位未被取地址、结果是循环内唯一写入、
/// 结果在循环头入口不活跃、候选所在块支配全部循环出口，禁止投机定义或陷阱指令。
private uint[] 选择外提指令(const ref 中间函数 函数, const ref 控制流图 控制流,
    const ref 支配关系结果 支配, const ref 自然循环 循环,
    const ref bool[] 取地址槽, const ref 活跃性结果 活跃, uint 头块)
{
    const size_t 槽数 = 函数.槽位表.length;
    auto 循环写槽 = new bool[槽数];
    auto 循环写次数 = new uint[槽数];
    foreach (b; 循环.体块)
    {
        const ref 块 = 控制流.块[b];
        foreach (i; 块.起始 .. 块.结束)
        {
            const ref 条 = 函数.指令表[i];
            const auto 模式 = 取操作码模式(条.操作);
            if (模式.写结果槽位 && 条.结果槽位 != 无槽位 &&
                条.结果槽位 < 槽数)
            {
                循环写槽[条.结果槽位] = true;
                ++循环写次数[条.结果槽位];
            }
        }
    }

    uint[] 出口目标;
    foreach (b; 循环.体块)
    {
        foreach (后继; 控制流.块[b].后继)
        {
            if (后继 < 控制流.块.length && !循环.体集合[后继])
                加入出口(出口目标, 后继);
        }
    }

    uint[] 选中;
    const auto 头起始 = 控制流.块[头块].起始;
    foreach (b; 循环.体块)
    {
        const ref 块 = 控制流.块[b];
        foreach (i; 块.起始 .. 块.结束)
        {
            const ref 条 = 函数.指令表[i];
            if (!是纯运算候选(函数, 条, 取地址槽))
                continue;
            const uint 结果槽 = 条.结果槽位;
            if (结果槽 >= 槽数 || 循环写次数[结果槽] != 1)
                continue;
            const auto 模式 = 取操作码模式(条.操作);
            bool 操作数合格 = true;
            void 检查操作数(uint 槽)
            {
                if (!操作数合格 || 槽 == 无槽位)
                    return;
                if (槽 >= 槽数 || 循环写槽[槽])
                {
                    操作数合格 = false;
                    return;
                }
                if (!操作数在循环前可用(函数, 控制流, 支配, 循环, 槽, 头块))
                    操作数合格 = false;
            }
            if (模式.读源槽内容)
                检查操作数(条.源槽位);
            if (模式.读次槽内容)
                检查操作数(条.次槽位);
            if (!操作数合格)
                continue;

            if (头起始 < 活跃.指令前活跃.length && 结果槽 < 活跃.槽位数 &&
                活跃.指令前活跃[头起始][结果槽])
                continue;

            bool 支配全部出口 = true;
            foreach (出口; 出口目标)
            {
                if (!块支配(支配, cast(uint) b, 出口))
                {
                    支配全部出口 = false;
                    break;
                }
            }
            if (!支配全部出口)
                continue;
            选中 ~= cast(uint) i;
        }
    }
    return 选中;
}

/// 将选中指令移动到循环头标号之前的新前驱块；改写全部外部入边跳转目标到新前驱标号，
/// 保留循环内回边指向原头标号以跳过前驱；同步尾调用线索与根序言边界。
private void 执行外提(ref 中间函数 函数, const ref 控制流图 控制流,
    const ref 自然循环 循环, const uint[] 选中索引)
{
    const uint 头块 = 循环.头块;
    const ref 头基本块 = 控制流.块[头块];
    const uint 头起始 = 头基本块.起始;
    const 标号号 头标号 = 头基本块.标号;

    auto 分配器 = 标号分配器.创建(函数);
    const 标号号 新标号 = 分配器.新标号();
    auto 旧表 = 函数.指令表.dup;

    // 外部直接跳转到循环头的指令改为跳转到新前驱标号。
    foreach (b; 0 .. 控制流.块.length)
    {
        if (循环.体集合[b])
            continue;
        const ref 块 = 控制流.块[b];
        if (块.结束 <= 块.起始 || 块.结束 > 旧表.length)
            continue;
        const size_t 末索引 = 块.结束 - 1;
        const auto 操作 = 旧表[末索引].操作;
        if ((操作 == 操作码.跳转 || 操作 == 操作码.条件真跳转 ||
             操作 == 操作码.条件假跳转) &&
            旧表[末索引].目标标号 == 头标号)
            旧表[末索引].目标标号 = 新标号;
    }

    auto 选中标记 = new bool[旧表.length];
    auto 外提 = 选中索引.dup;
    外提.sort();
    foreach (索引; 外提)
    {
        if (索引 < 选中标记.length)
            选中标记[索引] = true;
    }

    指令[] 新表;
    auto 旧到新 = new uint[旧表.length];
    foreach (i; 0 .. 旧到新.length)
        旧到新[i] = 无槽位;
    foreach (i; 0 .. 旧表.length)
    {
        if (i == 头起始)
        {
            auto 新标号条 = 指令.标号(新标号);
            新标号条.行 = 旧表[头起始].行;
            新标号条.列 = 旧表[头起始].列;
            新标号条.文件 = 旧表[头起始].文件;
            新表 ~= 新标号条;
            foreach (索引; 外提)
            {
                if (索引 >= 旧表.length || !选中标记[索引])
                    continue;
                旧到新[索引] = cast(uint) 新表.length;
                新表 ~= 旧表[索引];
            }
        }
        if (i < 选中标记.length && 选中标记[i])
            continue;
        旧到新[i] = cast(uint) 新表.length;
        新表 ~= 旧表[i];
    }
    同步指令映射(函数, 旧到新, cast(uint) 新表.length, false);
    函数.指令表 = 新表;
}

private bool 循环排序在前(const ref 自然循环 甲, const ref 自然循环 乙)
{
    if (甲.体块.length != 乙.体块.length)
        return 甲.体块.length < 乙.体块.length;
    return 甲.头块 < 乙.头块;
}

/// 基于自然循环与支配关系把安全的纯字/浮点不变量外提到循环前驱。
/// 每次只外提一个内层优先的安全循环并重新构建分析与根序言边界；
/// 无安全前驱、跨根序言、陷阱/副作用指令或可能改变可观察旧值的情形保持不变。
bool 循环不变量外提模块(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        while (true)
        {
            const auto 控制流 = 构建控制流图(函数);
            const auto 循环分析 = 分析自然循环(函数, 控制流);
            if (循环分析.循环.length == 0)
                break;
            const auto 取地址槽 = 被取地址槽(函数);
            const auto 活跃 = 分析活跃性(函数, 控制流);

            uint[] 顺序;
            foreach (i; 0 .. 循环分析.循环.length)
                顺序 ~= cast(uint) i;
            foreach (i; 1 .. 顺序.length)
            {
                const uint 当前 = 顺序[i];
                size_t j = i;
                while (j > 0 &&
                    循环排序在前(循环分析.循环[当前], 循环分析.循环[顺序[j - 1]]))
                {
                    顺序[j] = 顺序[j - 1];
                    --j;
                }
                顺序[j] = 当前;
            }

            bool 已外提 = false;
            foreach (序号; 顺序)
            {
                const ref 循环 = 循环分析.循环[序号];
                uint 头块;
                if (!可建立安全前驱(函数, 控制流, 循环, 头块))
                    continue;
                const auto 选中 = 选择外提指令(函数, 控制流, 循环分析.支配,
                    循环, 取地址槽, 活跃, 头块);
                if (选中.length == 0)
                    continue;
                执行外提(函数, 控制流, 循环, 选中);
                已外提 = true;
                任意变化 = true;
                break;
            }
            if (!已外提)
                break;
        }
    }
    return 任意变化;
}
