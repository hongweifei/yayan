module 后端.中间表示.分析.支配关系;

import 后端.中间表示.模块 : 中间函数;
import 后端.中间表示.分析.控制流 : 控制流图, 基本块, 构建控制流图, 无块;

/// 基本块支配关系结果；不可达块只支配自身且没有直接支配块。
struct 支配关系结果
{
    控制流图 控制流;
    uint 块数;
    /// 支配集合 [被支配块][支配块]；仅入口可达块之间建立支配关系。
    bool[][] 支配;
    /// 每个块的直接支配块；入口块、不可达块与无块函数为无块。
    uint[] 直接支配;
    /// 支配树子节点表 [支配块]。
    uint[][] 支配子;
    /// 支配边界 [块]：该块支配其前驱但不严格支配目标块的集合。
    uint[][] 支配边界;
}

private void 加入唯一(ref uint[] 列表, uint 值)
{
    foreach (项; 列表)
    {
        if (项 == 值)
            return;
    }
    列表 ~= 值;
}

/// 计算入口可达基本块支配集合、直接支配树与支配边界。
/// 使用迭代交集到不动点；不可达块不参与支配关系且查询保守返回 false。
支配关系结果 分析支配关系(const ref 中间函数 函数, const ref 控制流图 控制流)
{
    支配关系结果 结果;
    结果.控制流 = cast(控制流图) 控制流;
    const size_t 块数 = 控制流.块.length;
    结果.块数 = cast(uint) 块数;
    结果.支配 = new bool[][](块数);
    foreach (b; 0 .. 块数)
    {
        结果.支配[b] = new bool[块数];
        结果.支配[b][b] = true;
    }
    结果.直接支配 = new uint[块数];
    结果.支配子 = new uint[][](块数);
    结果.支配边界 = new uint[][](块数);
    foreach (b; 0 .. 块数)
        结果.直接支配[b] = 无块;

    if (块数 == 0)
        return 结果;

    const uint 入口 = 控制流.入口块;
    if (入口 < 块数 && 控制流.块[入口].可达)
    {
        // 入口块支配集合只含自身；其余可达块初始化为全部可达块再迭代求交。
        foreach (b; 0 .. 块数)
        {
            if (b == 入口 || !控制流.块[b].可达)
                continue;
            foreach (d; 0 .. 块数)
            {
                if (控制流.块[d].可达)
                    结果.支配[b][d] = true;
            }
            结果.支配[b][b] = true;
        }
    }

    bool 有变化 = true;
    while (有变化)
    {
        有变化 = false;
        foreach (b; 0 .. 块数)
        {
            if (b == 入口 || !控制流.块[b].可达)
                continue;
            bool 有前驱 = false;
            auto 新集合 = new bool[块数];
            foreach (前驱; 控制流.块[b].前驱)
            {
                if (前驱 >= 块数 || !控制流.块[前驱].可达)
                    continue;
                if (!有前驱)
                {
                    foreach (d; 0 .. 块数)
                        新集合[d] = 结果.支配[前驱][d];
                    有前驱 = true;
                }
                else
                {
                    foreach (d; 0 .. 块数)
                        新集合[d] = 新集合[d] && 结果.支配[前驱][d];
                }
            }
            if (!有前驱)
            {
                foreach (d; 0 .. 块数)
                    新集合[d] = false;
                新集合[b] = true;
            }
            else
                新集合[b] = true;
            foreach (d; 0 .. 块数)
            {
                if (结果.支配[b][d] != 新集合[d])
                {
                    结果.支配[b][d] = 新集合[d];
                    有变化 = true;
                }
            }
        }
    }

    // 由支配集合提取直接支配块：严格支配者中唯一被其他严格支配者支配的块。
    foreach (b; 0 .. 块数)
    {
        if (!控制流.块[b].可达 || b == 入口)
            continue;
        uint 候选 = 无块;
        bool 找到 = false;
        foreach (d; 0 .. 块数)
        {
            if (d == b || !结果.支配[b][d])
                continue;
            bool 是最深 = true;
            foreach (e; 0 .. 块数)
            {
                if (e == d || e == b || !结果.支配[b][e])
                    continue;
                if (!结果.支配[d][e])
                {
                    是最深 = false;
                    break;
                }
            }
            if (是最深)
            {
                候选 = cast(uint) d;
                找到 = true;
                break;
            }
        }
        if (找到)
            结果.直接支配[b] = 候选;
    }
    foreach (b; 0 .. 块数)
    {
        const auto 父 = 结果.直接支配[b];
        if (父 != 无块 && 父 < 块数)
            结果.支配子[父] ~= cast(uint) b;
    }

    // 支配边界：对每个可达块的前驱沿直接支配链上溯到该块的直接支配者。
    foreach (b; 0 .. 块数)
    {
        if (!控制流.块[b].可达)
            continue;
        const uint 停止 = 结果.直接支配[b];
        foreach (前驱; 控制流.块[b].前驱)
        {
            if (前驱 >= 块数 || !控制流.块[前驱].可达)
                continue;
            uint 游标 = 前驱;
            while (游标 != 无块 && 游标 != 停止)
            {
                加入唯一(结果.支配边界[游标], cast(uint) b);
                游标 = 结果.直接支配[游标];
            }
        }
    }
    return 结果;
}

/// 便捷入口：先构建控制流图后计算支配关系。
支配关系结果 分析支配关系(const ref 中间函数 函数)
{
    const auto 控制流 = 构建控制流图(函数);
    return 分析支配关系(函数, 控制流);
}

/// 判断支配块是否支配被支配块；索引越界或不可达支配关系返回 false。
bool 块支配(const ref 支配关系结果 结果, uint 支配块, uint 被支配块)
{
    return 支配块 < 结果.块数 && 被支配块 < 结果.块数 &&
        结果.支配[被支配块][支配块];
}

/// 判断支配块是否严格支配被支配块（二者不同且存在支配关系）。
bool 严格支配(const ref 支配关系结果 结果, uint 支配块, uint 被支配块)
{
    return 支配块 != 被支配块 && 块支配(结果, 支配块, 被支配块);
}

/// 查询块的直接支配块；入口块、不可达块或越界返回无块。
uint 直接支配块(const ref 支配关系结果 结果, uint 块索引)
{
    if (块索引 >= 结果.块数)
        return 无块;
    return 结果.直接支配[块索引];
}
