module 后端.中间表示.优化.可用表达式消除;

import 后端.中间表示.基础 : 槽位号, 无槽位, 槽位类别, 比较谓词, 内存宽度;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 构建控制流图, 被取地址槽;
import 后端.中间表示.优化.运算性质 : 是纯运算候选;

/// 纯字/浮点运算的可用表达式键；包含操作码、操作数槽及影响语义的标志字段。
private struct 表达式键
{
    操作码 操作;
    槽位号 源;
    槽位号 次;
    比较谓词 谓词;
    内存宽度 宽度;
    bool 无符号;
    bool 是数值;

    bool opEquals(const ref 表达式键 其他) const nothrow
    {
        return 操作 == 其他.操作 && 源 == 其他.源 && 次 == 其他.次 &&
            谓词 == 其他.谓词 && 宽度 == 其他.宽度 &&
            无符号 == 其他.无符号 && 是数值 == 其他.是数值;
    }

    size_t toHash() const nothrow
    {
        size_t 值 = cast(size_t) cast(ubyte) 操作;
        值 = 值 * 31 + cast(size_t) 源;
        值 = 值 * 31 + cast(size_t) 次;
        值 = 值 * 31 + cast(size_t) cast(ubyte) 谓词;
        值 = 值 * 31 + cast(size_t) cast(ubyte) 宽度;
        值 = 值 * 31 + (无符号 ? 1 : 0);
        值 = 值 * 31 + (是数值 ? 1 : 0);
        return 值;
    }
}

private 表达式键 构造键(const ref 指令 条)
{
    表达式键 键;
    键.操作 = 条.操作;
    键.源 = 条.源槽位;
    键.次 = 条.次槽位;
    键.谓词 = 条.谓词;
    键.宽度 = 条.宽度;
    键.无符号 = 条.无符号;
    键.是数值 = 条.是数值;
    return 键;
}

private uint[表达式键] 复制可用(const ref uint[表达式键] 源)
{
    uint[表达式键] 结果;
    foreach (键, 槽; 源)
        结果[键] = 槽;
    return 结果;
}

private bool 可用相同(const ref uint[表达式键] 甲, const ref uint[表达式键] 乙)
{
    if (甲.length != 乙.length)
        return false;
    foreach (键, 槽; 甲)
    {
        auto 位置 = 键 in 乙;
        if (位置 is null || *位置 != 槽)
            return false;
    }
    return true;
}

/// 写入槽位后使所有以该槽为操作数或存储结果的可用表达式失效。
private void 失效写(ref uint[表达式键] 可用, uint 写槽)
{
    if (写槽 == 无槽位)
        return;
    表达式键[] 删除;
    foreach (键, 结果槽; 可用)
    {
        if (结果槽 == 写槽 || 键.源 == 写槽 || 键.次 == 写槽)
            删除 ~= 键;
    }
    foreach (键; 删除)
        可用.remove(键);
}

private uint[表达式键] 计算入口可用(const ref 控制流图 控制流, size_t 块索引,
    const ref uint[表达式键][] 出口可用, const ref bool[] 已处理)
{
    if (块索引 == 控制流.入口块)
        return null;
    uint[表达式键] 入;
    bool 有前驱 = false;
    foreach (前驱; 控制流.块[块索引].前驱)
    {
        if (前驱 >= 出口可用.length || !已处理[前驱])
            continue;
        if (!有前驱)
        {
            入 = 复制可用(出口可用[前驱]);
            有前驱 = true;
        }
        else
        {
            表达式键[] 删除;
            foreach (键, 槽; 入)
            {
                auto 位置 = 键 in 出口可用[前驱];
                if (位置 is null || *位置 != 槽)
                    删除 ~= 键;
            }
            foreach (键; 删除)
                入.remove(键);
        }
    }
    if (!有前驱)
        return null;
    return 入;
}

/// 以给定可用表达式集合处理一条指令：若操作数与结果相同表达式已可用且存储结果不同，
/// 改写为从已有结果到当前结果的复制字；随后失效被写槽涉及的表达式并记录当前表达式。
private void 处理指令(const ref 中间函数 函数, const ref bool[] 取地址槽,
    const ref 指令 原条, ref uint[表达式键] 可用, bool 允许改写,
    ref bool 变化, ref 指令 新条)
{
    新条 = cast(指令) 原条;
    const bool 候选 = 是纯运算候选(函数, 原条, 取地址槽);
    表达式键 键;
    if (候选)
        键 = 构造键(原条);

    const auto 模式 = 取操作码模式(原条.操作);
    uint 写槽 = 无槽位;
    if (模式.写结果槽位 && 原条.结果槽位 != 无槽位 &&
        原条.结果槽位 < 函数.槽位表.length)
        写槽 = 原条.结果槽位;

    bool 可复用既有 = false;
    uint 既有结果 = 无槽位;
    if (候选)
    {
        auto 位置 = 键 in 可用;
        if (位置 !is null && *位置 != 原条.结果槽位 &&
            *位置 < 函数.槽位表.length &&
            !(*位置 < 取地址槽.length && 取地址槽[*位置]))
        {
            可复用既有 = true;
            既有结果 = *位置;
            if (允许改写)
            {
                auto 复制条 = 指令.复制字(原条.结果槽位, 既有结果);
                复制条.行 = 原条.行;
                复制条.列 = 原条.列;
                复制条.文件 = 原条.文件;
                新条 = 复制条;
                变化 = true;
            }
        }
    }

    if (写槽 != 无槽位)
        失效写(可用, 写槽);

    if (候选 && 写槽 != 无槽位 && 写槽 != 键.源 && 写槽 != 键.次)
    {
        if (原条.结果槽位 < 函数.槽位表.length &&
            !(原条.结果槽位 < 取地址槽.length && 取地址槽[原条.结果槽位]))
        {
            // 复用既有结果时保留原结果槽映射，使循环回边与入口路径的可用结果保持稳定。
            if (可复用既有 && 既有结果 != 写槽)
                可用[键] = 既有结果;
            else
                可用[键] = 写槽;
        }
    }
}

/// 基于可用表达式数据流在支配路径上消除重复纯字/浮点运算。
/// 仅在操作数与存储结果未被重写、全部前驱具有同一表达式与同一结果槽时替换；
/// 汇合点不可用或未支配位置不求值消除；排除陷阱、内存、调用、地址与值槽操作；
/// 替换保留原指令源位置，不改变指令数量与尾调用线索下标。
bool 可用表达式消除模块(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0 || 函数.槽位表.length == 0)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        const auto 取地址槽 = 被取地址槽(函数);
        const size_t 块数 = 控制流.块.length;
        if (块数 == 0)
            continue;

        auto 入口可用 = new uint[表达式键][](块数);
        auto 出口可用 = new uint[表达式键][](块数);
        auto 已排队 = new bool[块数];
        auto 已处理 = new bool[块数];
        size_t[] 队列;
        void 入队(size_t b)
        {
            if (b < 块数 && !已排队[b])
            {
                已排队[b] = true;
                队列 ~= b;
            }
        }
        入队(控制流.入口块);
        for (size_t 头 = 0; 头 < 队列.length; ++头)
        {
            const size_t b = 队列[头];
            已排队[b] = false;
            auto 入 = 计算入口可用(控制流, b, 出口可用, 已处理);
            入口可用[b] = 入;
            auto 状态 = 复制可用(入);
            const ref 块 = 控制流.块[b];
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    状态 = null;
                    continue;
                }
                const ref 条 = 函数.指令表[i];
                指令 假新条;
                bool 假变化 = false;
                处理指令(函数, 取地址槽, 条, 状态, false, 假变化, 假新条);
            }
            const bool 首次 = !已处理[b];
            已处理[b] = true;
            if (!首次 && 可用相同(出口可用[b], 状态))
                continue;
            出口可用[b] = 状态;
            foreach (后继; 控制流.块[b].后继)
            {
                if (后继 < 块数 && 控制流.块[后继].可达)
                    入队(后继);
            }
        }

        foreach (b; 0 .. 块数)
        {
            if (!已处理[b])
                continue;
            const ref 块 = 控制流.块[b];
            auto 状态 = 复制可用(入口可用[b]);
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    状态 = null;
                    continue;
                }
                const ref 原条 = 函数.指令表[i];
                指令 新条;
                bool 本条变化 = false;
                处理指令(函数, 取地址槽, 原条, 状态, true, 本条变化, 新条);
                if (本条变化)
                {
                    函数.指令表[i] = 新条;
                    任意变化 = true;
                }
            }
        }
    }
    return 任意变化;
}
