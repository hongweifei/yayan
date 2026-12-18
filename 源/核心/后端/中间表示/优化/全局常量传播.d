module 后端.中间表示.优化.全局常量传播;

import 后端.中间表示.基础 : 槽位号, 无槽位, 槽位类别;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 构建控制流图, 被取地址槽;
import 后端.中间表示.优化.常量求值 : 折叠字二元, 折叠比较, 折叠转换;

private struct 常量状态
{
    bool[] 有效;
    ulong[] 值;
}

private 常量状态 新建状态(size_t 槽数)
{
    常量状态 状态;
    状态.有效 = new bool[槽数];
    状态.值 = new ulong[槽数];
    return 状态;
}

private 常量状态 复制状态(const ref 常量状态 源)
{
    常量状态 状态;
    状态.有效 = 源.有效.dup;
    状态.值 = 源.值.dup;
    return 状态;
}

private void 清空状态(ref 常量状态 状态)
{
    foreach (i; 0 .. 状态.有效.length)
    {
        状态.有效[i] = false;
        状态.值[i] = 0;
    }
}

private bool 状态相同(const ref 常量状态 甲, const ref 常量状态 乙)
{
    if (甲.有效.length != 乙.有效.length)
        return false;
    foreach (i; 0 .. 甲.有效.length)
    {
        if (甲.有效[i] != 乙.有效[i])
            return false;
        if (甲.有效[i] && 甲.值[i] != 乙.值[i])
            return false;
    }
    return true;
}

private bool 是有效字槽(const ref 中间函数 函数, uint 槽, const ref bool[] 取地址槽)
{
    if (槽 == 无槽位 || 槽 >= 函数.槽位表.length)
        return false;
    if (函数.槽位表[槽].类别 != 槽位类别.字)
        return false;
    if (槽 < 取地址槽.length && 取地址槽[槽])
        return false;
    return true;
}

private void 设已知(ref 常量状态 状态, const ref 中间函数 函数,
    const ref bool[] 取地址槽, uint 槽, ulong 值)
{
    if (槽 >= 状态.有效.length || !是有效字槽(函数, 槽, 取地址槽))
        return;
    状态.有效[槽] = true;
    状态.值[槽] = 值;
}

private void 清未知(ref 常量状态 状态, uint 槽)
{
    if (槽 == 无槽位 || 槽 >= 状态.有效.length)
        return;
    状态.有效[槽] = false;
    状态.值[槽] = 0;
}

private bool 读已知(const ref 常量状态 状态, const ref 中间函数 函数,
    const ref bool[] 取地址槽, uint 槽, out ulong 值)
{
    值 = 0;
    if (槽 == 无槽位 || 槽 >= 状态.有效.length ||
        !是有效字槽(函数, 槽, 取地址槽) || !状态.有效[槽])
        return false;
    值 = 状态.值[槽];
    return true;
}

/// 在给定入口常量状态下判断指令是否可安全折叠为立即数结果。
/// 除零、最小有符号数除以负一等可能陷阱的字除法与取余返回 false。
private bool 尝试折叠(const ref 中间函数 函数, const ref bool[] 取地址槽,
    const ref 指令 条, const ref 常量状态 状态, out ulong 结果)
{
    结果 = 0;
    if (!是有效字槽(函数, 条.结果槽位, 取地址槽))
        return false;
    switch (条.操作)
    {
        case 操作码.复制字:
            return 读已知(状态, 函数, 取地址槽, 条.源槽位, 结果);
        case 操作码.字取反:
        {
            ulong 源值;
            if (!读已知(状态, 函数, 取地址槽, 条.源槽位, 源值))
                return false;
            结果 = ~源值;
            return true;
        }
        case 操作码.字加:
        case 操作码.字减:
        case 操作码.字乘:
        case 操作码.字除:
        case 操作码.字余:
        case 操作码.字按位与:
        case 操作码.字按位或:
        case 操作码.字按位异或:
        case 操作码.字左移:
        case 操作码.字右移:
        {
            ulong 左值;
            ulong 右值;
            if (!读已知(状态, 函数, 取地址槽, 条.源槽位, 左值) ||
                !读已知(状态, 函数, 取地址槽, 条.次槽位, 右值))
                return false;
            return 折叠字二元(条, 左值, 右值, 结果);
        }
        case 操作码.字比较:
        {
            ulong 左值;
            ulong 右值;
            if (!读已知(状态, 函数, 取地址槽, 条.源槽位, 左值) ||
                !读已知(状态, 函数, 取地址槽, 条.次槽位, 右值))
                return false;
            return 折叠比较(条, 左值, 右值, 结果);
        }
        case 操作码.符号扩展:
        case 操作码.零扩展:
        case 操作码.截断:
        {
            ulong 源值;
            if (!读已知(状态, 函数, 取地址槽, 条.源槽位, 源值))
                return false;
            return 折叠转换(条, 源值, 结果);
        }
        default:
            return false;
    }
}

/// 转移一条指令的常量状态；允许改写时同时给出折叠后的立即数指令。
/// 调用、写内存、端口写、内存屏障与系统调用清空全部已知常量；
/// 其它写结果槽位的指令清除该结果槽常量；复制与立即数分别传播/建立常量。
private void 处理指令(const ref 中间函数 函数, const ref bool[] 取地址槽,
    const ref 指令 条, ref 常量状态 状态, bool 允许改写, ref bool 变化,
    ref 指令 新条)
{
    新条 = cast(指令) 条;
    ulong 结果值;
    if (尝试折叠(函数, 取地址槽, 条, 状态, 结果值))
    {
        if (允许改写)
        {
            auto 折叠条 = 指令.立即数(条.结果槽位, 结果值);
            折叠条.行 = 条.行;
            折叠条.列 = 条.列;
            折叠条.文件 = 条.文件;
            新条 = 折叠条;
            变化 = true;
        }
        设已知(状态, 函数, 取地址槽, 条.结果槽位, 结果值);
        return;
    }
    if (条.操作 == 操作码.复制字)
    {
        清未知(状态, 条.结果槽位);
        return;
    }
    if (条.操作 == 操作码.立即数)
    {
        设已知(状态, 函数, 取地址槽, 条.结果槽位, 条.立即字);
        return;
    }
    const auto 模式 = 取操作码模式(条.操作);
    if (模式.是否调用 || 模式.是否写内存 ||
        条.操作 == 操作码.端口写 || 条.操作 == 操作码.内存屏障 ||
        条.操作 == 操作码.系统调用)
    {
        清空状态(状态);
        return;
    }
    if (模式.写结果槽位 && 条.结果槽位 != 无槽位)
        清未知(状态, 条.结果槽位);
}

private 常量状态 计算入口状态(const ref 控制流图 控制流, size_t 块索引,
    const ref 常量状态[] 出口状态, const ref bool[] 已处理, size_t 槽数)
{
    if (块索引 == 控制流.入口块)
        return 新建状态(槽数);
    常量状态 入;
    bool 有前驱 = false;
    foreach (前驱; 控制流.块[块索引].前驱)
    {
        if (前驱 >= 出口状态.length || !已处理[前驱])
            continue;
        if (!有前驱)
        {
            入 = 复制状态(出口状态[前驱]);
            有前驱 = true;
        }
        else
        {
            foreach (槽; 0 .. 槽数)
            {
                if (!入.有效[槽])
                    continue;
                if (!出口状态[前驱].有效[槽] ||
                    入.值[槽] != 出口状态[前驱].值[槽])
                {
                    入.有效[槽] = false;
                    入.值[槽] = 0;
                }
            }
        }
    }
    if (!有前驱)
        return 新建状态(槽数);
    return 入;
}

private void 转移块(const ref 中间函数 函数, const ref bool[] 取地址槽,
    const ref 控制流图 控制流, size_t 块索引, ref 常量状态 状态)
{
    const ref 块 = 控制流.块[块索引];
    foreach (i; 块.起始 .. 块.结束)
    {
        if (i < 函数.根序言长度)
        {
            清空状态(状态);
            continue;
        }
        const ref 条 = 函数.指令表[i];
        指令 新条;
        bool 假变化 = false;
        处理指令(函数, 取地址槽, 条, 状态, false, 假变化, 新条);
    }
}

/// 跨基本块对字槽执行常量传播并折叠可安全精确计算的纯字指令。
/// 取地址槽不参与常量传播；调用、外部写入、内存屏障、端口写与系统调用清空已知；
/// CFG 汇合要求全部前驱常量子相同；根序言前缀保持原样且清空跨边界常量状态。
bool 全局常量传播模块(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        const auto 取地址槽 = 被取地址槽(函数);
        const size_t 槽数 = 函数.槽位表.length;
        const size_t 块数 = 控制流.块.length;
        if (块数 == 0)
            continue;

        auto 入口状态 = new 常量状态[块数];
        auto 出口状态 = new 常量状态[块数];
        foreach (b; 0 .. 块数)
        {
            入口状态[b] = 新建状态(槽数);
            出口状态[b] = 新建状态(槽数);
        }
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
            auto 入 = 计算入口状态(控制流, b, 出口状态, 已处理, 槽数);
            入口状态[b] = 入;
            auto 状态 = 复制状态(入);
            转移块(函数, 取地址槽, 控制流, b, 状态);
            const bool 首次 = !已处理[b];
            已处理[b] = true;
            if (!首次 && 状态相同(出口状态[b], 状态))
                continue;
            出口状态[b] = 状态;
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
            auto 状态 = 复制状态(入口状态[b]);
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    清空状态(状态);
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
