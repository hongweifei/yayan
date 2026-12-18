module 后端.中间表示.优化.全局复制传播;

import 后端.中间表示.基础 : 槽位号, 槽位类别, 无槽位;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式, 槽位读取方式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 构建控制流图, 被取地址槽;

private uint[] 新建映射(size_t 槽数)
{
    auto 映射 = new uint[槽数];
    foreach (i; 0 .. 槽数)
        映射[i] = 无槽位;
    return 映射;
}

private void 清空映射(ref uint[] 映射)
{
    foreach (i; 0 .. 映射.length)
        映射[i] = 无槽位;
}

private bool 映射相同(const ref uint[] 甲, const ref uint[] 乙)
{
    if (甲.length != 乙.length)
        return false;
    foreach (i; 0 .. 甲.length)
    {
        if (甲[i] != 乙[i])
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

private uint 解析复制(const ref uint[] 映射, uint 槽)
{
    uint 当前 = 槽;
    foreach (_; 0 .. 映射.length)
    {
        if (当前 >= 映射.length || 映射[当前] == 无槽位)
            break;
        当前 = 映射[当前];
    }
    return 当前;
}

private void 失效写(ref uint[] 映射, uint 写槽)
{
    if (写槽 == 无槽位)
        return;
    foreach (i; 0 .. 映射.length)
    {
        if (映射[i] != 无槽位 && (i == 写槽 || 映射[i] == 写槽))
            映射[i] = 无槽位;
    }
}

/// 处理单条指令的复制关系：先按当前映射改写读取槽，再记录写入失效与新的字槽复制。
/// 写入任一涉及槽使相关复制失效；调用、写内存、端口写、内存屏障与系统调用清空全部映射。
private void 处理指令(const ref 中间函数 函数, const ref bool[] 取地址槽,
    const ref 指令 原条, ref uint[] 映射, bool 允许改写, ref bool 变化,
    ref 指令 新条)
{
    指令 条 = cast(指令) 原条;
    条.参数槽位 = 原条.参数槽位.dup;
    新条 = 条;
    const auto 模式 = 取操作码模式(条.操作);
    bool 本条变化 = false;

    void 替换读(ref 槽位号 槽)
    {
        if (槽 == 无槽位 || 槽 >= 映射.length)
            return;
        if (槽 >= 函数.槽位表.length || 函数.槽位表[槽].类别 != 槽位类别.字)
            return;
        const uint 新槽 = 解析复制(映射, 槽);
        if (新槽 != 槽 && 是有效字槽(函数, 新槽, 取地址槽))
        {
            槽 = 新槽;
            本条变化 = true;
        }
    }

    if (模式.读源槽内容)
        替换读(条.源槽位);
    if (模式.读次槽内容)
        替换读(条.次槽位);
    if (模式.读参数槽内容)
    {
        foreach (ref 槽; 条.参数槽位)
            替换读(槽);
    }

    const uint 写槽 = (模式.写结果槽位 && 条.结果槽位 != 无槽位 &&
        条.结果槽位 < 映射.length) ? 条.结果槽位 : 无槽位;
    if (模式.是否调用 || 模式.是否写内存 ||
        条.操作 == 操作码.端口写 || 条.操作 == 操作码.内存屏障 ||
        条.操作 == 操作码.系统调用)
    {
        清空映射(映射);
    }
    else
    {
        if (写槽 != 无槽位)
            失效写(映射, 写槽);
        if (条.操作 == 操作码.复制字 && 写槽 != 无槽位 &&
            原条.源槽位 != 无槽位 && 写槽 != 原条.源槽位 &&
            模式.源.读取 == 槽位读取方式.读内容 &&
            是有效字槽(函数, 写槽, 取地址槽) &&
            是有效字槽(函数, 原条.源槽位, 取地址槽))
        {
            // 记录原始复制源而不记录解析后的根槽，使数据流传递函数只依赖固定指令且单调收敛。
            映射[写槽] = 原条.源槽位;
        }
    }

    if (允许改写 && 本条变化)
    {
        新条 = cast(指令) 条;
        变化 = true;
    }
}

private uint[] 计算入口映射(const ref 控制流图 控制流, size_t 块索引,
    const ref uint[][] 出口映射, const ref bool[] 已处理, size_t 槽数)
{
    if (块索引 == 控制流.入口块)
        return 新建映射(槽数);
    uint[] 入;
    bool 有前驱 = false;
    foreach (前驱; 控制流.块[块索引].前驱)
    {
        if (前驱 >= 出口映射.length || !已处理[前驱])
            continue;
        if (!有前驱)
        {
            入 = 出口映射[前驱].dup;
            有前驱 = true;
        }
        else
        {
            foreach (槽; 0 .. 槽数)
            {
                if (入[槽] != 出口映射[前驱][槽])
                    入[槽] = 无槽位;
            }
        }
    }
    if (!有前驱)
        return 新建映射(槽数);
    return 入;
}

/// 在 CFG 数据流上对字槽执行全局复制传播；只在支配或所有前驱一致处传播复制关系。
/// 不复制值槽、不传播被取地址槽；写入任一涉及槽、调用、外部写入或汇合冲突时失效；
/// 根序言前缀保持原样且清空跨边界复制状态。返回是否改写了指令读取槽。
bool 全局复制传播模块(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0 || 函数.槽位表.length == 0)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        const auto 取地址槽 = 被取地址槽(函数);
        const size_t 槽数 = 函数.槽位表.length;
        const size_t 块数 = 控制流.块.length;
        if (块数 == 0)
            continue;

        auto 入口映射 = new uint[][](块数);
        auto 出口映射 = new uint[][](块数);
        foreach (b; 0 .. 块数)
        {
            入口映射[b] = 新建映射(槽数);
            出口映射[b] = 新建映射(槽数);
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
            auto 入 = 计算入口映射(控制流, b, 出口映射, 已处理, 槽数);
            入口映射[b] = 入;
            auto 状态 = 入.dup;
            const ref 块 = 控制流.块[b];
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    清空映射(状态);
                    continue;
                }
                const ref 条 = 函数.指令表[i];
                指令 假新条;
                bool 假变化 = false;
                处理指令(函数, 取地址槽, 条, 状态, false, 假变化, 假新条);
            }
            const bool 首次 = !已处理[b];
            已处理[b] = true;
            if (!首次 && 映射相同(出口映射[b], 状态))
                continue;
            出口映射[b] = 状态;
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
            auto 状态 = 入口映射[b].dup;
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    清空映射(状态);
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
