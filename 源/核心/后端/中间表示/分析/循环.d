module 后端.中间表示.分析.循环;

import std.algorithm.sorting : sort;

import 后端.中间表示.模块 : 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 构建控制流图, 无块;
import 后端.中间表示.分析.支配关系 : 支配关系结果, 分析支配关系, 块支配;

/// 无外层循环编号哨兵。
enum uint 无循环 = uint.max;

/// 一个以支配回边识别的自然循环；块集合与锁列表均按编号升序稳定排列。
struct 自然循环
{
    /// 循环头块：支配所有循环体块并接收全部回边。
    uint 头块;
    /// 回边源块（锁块）列表，升序且无重复；自循环时包含头块自身。
    uint[] 尾块;
    /// 循环体块编号升序列表，始终包含头块。
    uint[] 体块;
    /// 按全模块块下标标记的循环体成员关系。
    bool[] 体集合;
    /// 循环外直接指向循环头的块列表，升序且无重复。
    uint[] 外部前驱;
    /// 直接外层循环编号；无外层循环为无循环。
    uint 外层循环 = 无循环;
}

/// 自然循环分析结果，保留控制流图与支配关系供上层优化使用。
struct 循环分析结果
{
    控制流图 控制流;
    支配关系结果 支配;
    自然循环[] 循环;
}

/// 分析入口可达块中的自然循环：对每条满足头块支配尾块的回边，
/// 从尾块沿前驱反向收集不经过头块的块组成循环体；同一头块的多个回边合并。
/// 不可达块不参与循环识别，输入含不可达块或自循环时仍安全返回。
循环分析结果 分析自然循环(const ref 中间函数 函数, const ref 控制流图 控制流)
{
    循环分析结果 结果;
    结果.控制流 = cast(控制流图) 控制流;
    结果.支配 = 分析支配关系(函数, 控制流);
    const size_t 块数 = 控制流.块.length;
    if (块数 == 0)
        return 结果;

    auto 尾表 = new uint[][](块数);
    foreach (u; 0 .. 块数)
    {
        if (!控制流.块[u].可达)
            continue;
        foreach (h; 控制流.块[u].后继)
        {
            if (h >= 块数 || !控制流.块[h].可达)
                continue;
            if (!块支配(结果.支配, h, cast(uint) u))
                continue;
            bool 已有 = false;
            foreach (项; 尾表[h])
            {
                if (项 == cast(uint) u)
                {
                    已有 = true;
                    break;
                }
            }
            if (!已有)
                尾表[h] ~= cast(uint) u;
        }
    }

    foreach (h; 0 .. 块数)
    {
        if (尾表[h].length == 0)
            continue;
        auto 成员 = new bool[块数];
        成员[h] = true;
        foreach (锁; 尾表[h])
        {
            if (成员[锁])
                continue;
            成员[锁] = true;
            uint[] 栈 = [锁];
            while (栈.length > 0)
            {
                const auto 当前 = 栈[$ - 1];
                栈.length -= 1;
                foreach (前驱; 控制流.块[当前].前驱)
                {
                    if (前驱 >= 块数 || 前驱 == h || 成员[前驱])
                        continue;
                    if (!控制流.块[前驱].可达)
                        continue;
                    成员[前驱] = true;
                    栈 ~= 前驱;
                }
            }
        }

        自然循环 循环;
        循环.头块 = cast(uint) h;
        循环.体集合 = 成员;
        foreach (b; 0 .. 块数)
        {
            if (成员[b])
                循环.体块 ~= cast(uint) b;
        }
        auto 锁列表 = 尾表[h].dup;
        锁列表.sort();
        循环.尾块 = 锁列表;
        foreach (b; 0 .. 块数)
        {
            if (成员[b] || !控制流.块[b].可达)
                continue;
            foreach (后继; 控制流.块[b].后继)
            {
                if (后继 == h)
                {
                    bool 已有 = false;
                    foreach (项; 循环.外部前驱)
                    {
                        if (项 == cast(uint) b)
                        {
                            已有 = true;
                            break;
                        }
                    }
                    if (!已有)
                        循环.外部前驱 ~= cast(uint) b;
                    break;
                }
            }
        }
        结果.循环 ~= 循环;
    }

    // 由循环体包含关系确定直接外层循环：选择包含本循环头且体最小的外层循环。
    foreach (i; 0 .. 结果.循环.length)
    {
        uint 最佳 = 无循环;
        size_t 最佳体长 = size_t.max;
        foreach (j; 0 .. 结果.循环.length)
        {
            if (i == j)
                continue;
            const auto 外层 = 结果.循环[j];
            if (结果.循环[i].头块 >= 外层.体集合.length ||
                !外层.体集合[结果.循环[i].头块])
                continue;
            if (外层.体块.length <= 结果.循环[i].体块.length)
                continue;
            if (外层.体块.length < 最佳体长 ||
                (外层.体块.length == 最佳体长 &&
                 (最佳 == 无循环 || 外层.头块 < 结果.循环[最佳].头块)))
            {
                最佳 = cast(uint) j;
                最佳体长 = 外层.体块.length;
            }
        }
        结果.循环[i].外层循环 = 最佳;
    }
    return 结果;
}

/// 便捷入口：先构建控制流图后分析自然循环。
循环分析结果 分析自然循环(const ref 中间函数 函数)
{
    const auto 控制流 = 构建控制流图(函数);
    return 分析自然循环(函数, 控制流);
}

/// 查询块是否属于指定自然循环；越界返回 false。
bool 循环包含块(const ref 自然循环 循环, uint 块索引)
{
    return 块索引 < 循环.体集合.length && 循环.体集合[块索引];
}

/// 查询外层循环编号是否包含内层循环编号；索引越界或相同返回 false。
bool 循环包含循环(const ref 循环分析结果 结果, uint 外层序号, uint 内层序号)
{
    if (外层序号 >= 结果.循环.length || 内层序号 >= 结果.循环.length ||
        外层序号 == 内层序号)
        return false;
    const auto 内层头 = 结果.循环[内层序号].头块;
    return 内层头 < 结果.循环[外层序号].体集合.length &&
        结果.循环[外层序号].体集合[内层头];
}

/// 返回指定循环的直接外层循环编号；无外层循环或越界返回无循环。
uint 外层循环编号(const ref 循环分析结果 结果, uint 循环序号)
{
    if (循环序号 >= 结果.循环.length)
        return 无循环;
    return 结果.循环[循环序号].外层循环;
}
