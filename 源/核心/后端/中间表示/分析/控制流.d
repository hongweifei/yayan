module 后端.中间表示.分析.控制流;

import std.conv : to;

import 后端.中间表示.基础 : 标号号, 无标号, 槽位号, 无槽位;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式, 槽位读取方式;
import 后端.中间表示.模块 : 中间函数;

/// 无效块索引哨兵。
enum uint 无块 = uint.max;

/// 一个基本块覆盖指令表的半开区间 [起始, 结束)。
/// 标号指令属于其所在块的第一个指令；连续的标号会产生仅包含标号指令的空体块。
struct 基本块
{
    uint 起始;
    uint 结束;
    uint[] 前驱;
    uint[] 后继;
    标号号 标号 = 无标号;
    bool 可达;
}

/// 中间函数的控制流图。
struct 控制流图
{
    基本块[] 块;
    /// 每条指令所属的块索引，长度等于指令表长度。
    uint[] 指令块;
    /// 标号到块索引的映射。
    uint[标号号] 标号块;
    /// 入口块索引；无指令函数为 `无块`。
    uint 入口块 = 无块;
}

private bool 是块终止指令(操作码 操作)
{
    const auto 模式 = 取操作码模式(操作);
    return 模式.是否终止 || 模式.是否分支;
}

private uint 查找标号块(const ref 控制流图 图, 标号号 标号, string 上下文)
{
    if (标号 == 无标号)
        throw new Exception("控制流分析：" ~ 上下文 ~ "缺少目标标号。");
    auto 位置 = 标号 in 图.标号块;
    if (位置 is null)
        throw new Exception("控制流分析：" ~ 上下文 ~ "目标标号 " ~ to!string(标号) ~
            " 未定义。");
    return *位置;
}

/// 为函数构建基本块控制流图。
///
/// 每个 `标号` 指令开启一个基本块，`跳转`、条件跳转和 `返回` 结束当前块。
/// 连续标号产生只含标号指令的块并按顺序贯穿；入口块固定为 0，即使首条指令是标号。
/// 非法或缺失目标标号在构建时抛出明确异常。
控制流图 构建控制流图(const ref 中间函数 函数)
{
    控制流图 图;
    const auto 指令表 = 函数.指令表;
    if (指令表.length == 0)
        return 图;

    size_t[标号号] 标号指令位置;
    foreach (i, 条; 指令表)
    {
        if (条.操作 != 操作码.标号)
            continue;
        if (条.目标标号 == 无标号)
            throw new Exception("控制流分析：函数“" ~ 函数.函数键 ~
                "”第 " ~ to!string(i) ~ " 条标号指令缺少标号值。");
        if (条.目标标号 in 标号指令位置)
            throw new Exception("控制流分析：函数“" ~ 函数.函数键 ~
                "”的标号 " ~ to!string(条.目标标号) ~ " 重复定义。");
        标号指令位置[条.目标标号] = i;
    }

    图.指令块 = new uint[指令表.length];
    size_t 起始 = 0;
    while (起始 < 指令表.length)
    {
        size_t i = 起始;
        size_t 结束 = 指令表.length;
        while (i < 指令表.length)
        {
            const 操作 = 指令表[i].操作;
            if (i > 起始 && 操作 == 操作码.标号)
            {
                结束 = i;
                break;
            }
            if (是块终止指令(操作))
            {
                结束 = i + 1;
                break;
            }
            ++i;
        }

        基本块 块;
        块.起始 = cast(uint) 起始;
        块.结束 = cast(uint) 结束;
        if (指令表[起始].操作 == 操作码.标号)
            块.标号 = 指令表[起始].目标标号;
        const uint 块号 = cast(uint) 图.块.length;
        图.块 ~= 块;
        foreach (j; 起始 .. 结束)
            图.指令块[j] = 块号;
        起始 = 结束;
    }

    foreach (标号, 指令位置; 标号指令位置)
        图.标号块[标号] = 图.指令块[指令位置];
    图.入口块 = 0;

    void 添加后继(uint 块号, uint 目标块)
    {
        if (目标块 >= 图.块.length)
            return;
        foreach (已有; 图.块[块号].后继)
        {
            if (已有 == 目标块)
                return;
        }
        图.块[块号].后继 ~= 目标块;
        图.块[目标块].前驱 ~= 块号;
    }

    foreach (块号, 块; 图.块)
    {
        if (块.结束 == 块.起始)
            continue;
        const ref 末条 = 指令表[块.结束 - 1];
        const string 上下文 = "函数“" ~ 函数.函数键 ~ "”第 " ~
            to!string(块.结束 - 1) ~ " 条指令";
        if (取操作码模式(末条.操作).是否终止)
            continue;
        if (末条.操作 == 操作码.跳转)
        {
            添加后继(cast(uint) 块号, 查找标号块(图, 末条.目标标号, 上下文));
            continue;
        }
        if (末条.操作 == 操作码.条件真跳转 || 末条.操作 == 操作码.条件假跳转)
        {
            添加后继(cast(uint) 块号, 查找标号块(图, 末条.目标标号, 上下文));
            if (块号 + 1 < 图.块.length)
                添加后继(cast(uint) 块号, cast(uint)(块号 + 1));
            continue;
        }
        if (块号 + 1 < 图.块.length)
            添加后继(cast(uint) 块号, cast(uint)(块号 + 1));
    }

    auto 已到达 = new bool[图.块.length];
    size_t[] 待访问 = [0];
    已到达[0] = true;
    for (size_t 头 = 0; 头 < 待访问.length; ++头)
    {
        const auto 当前 = 待访问[头];
        foreach (后继; 图.块[当前].后继)
        {
            if (!已到达[后继])
            {
                已到达[后继] = true;
                待访问 ~= 后继;
            }
        }
    }
    foreach (i, ref 块; 图.块)
        块.可达 = 已到达[i];
    return 图;
}

bool 块可达(const ref 控制流图 图, uint 块索引)
{
    return 块索引 < 图.块.length && 图.块[块索引].可达;
}

bool 指令可达(const ref 控制流图 图, uint 指令索引)
{
    if (指令索引 >= 图.指令块.length)
        return false;
    const auto 块索引 = 图.指令块[指令索引];
    return 块索引 < 图.块.length && 图.块[块索引].可达;
}

uint 指令所在块(const ref 控制流图 图, uint 指令索引)
{
    if (指令索引 >= 图.指令块.length)
        return 无块;
    return 图.指令块[指令索引];
}

uint 标号所在块(const ref 控制流图 图, 标号号 标号)
{
    auto 位置 = 标号 in 图.标号块;
    return 位置 is null ? 无块 : *位置;
}

uint[] 可达块(const ref 控制流图 图)
{
    uint[] 结果;
    foreach (i, 块; 图.块)
        if (块.可达)
            结果 ~= cast(uint) i;
    return 结果;
}

uint[] 可达指令(const ref 控制流图 图)
{
    uint[] 结果;
    foreach (i, 块索引; 图.指令块)
    {
        if (块索引 < 图.块.length && 图.块[块索引].可达)
            结果 ~= cast(uint) i;
    }
    return 结果;
}

/// 返回槽位是否被取地址。按模式标记所有读取方式为“取地址”的槽位。
bool[] 被取地址槽(const ref 中间函数 函数)
{
    auto 结果 = new bool[函数.槽位表.length];
    foreach (条; 函数.指令表)
    {
        const auto 模式 = 取操作码模式(条.操作);
        void 标记取址(槽位号 槽, 槽位读取方式 读取)
        {
            if (读取 == 槽位读取方式.取地址 && 槽 != 无槽位 &&
                槽 < 结果.length)
                结果[槽] = true;
        }
        标记取址(条.源槽位, 模式.源.读取);
        标记取址(条.次槽位, 模式.次.读取);
        foreach (槽; 条.参数槽位)
            标记取址(槽, 模式.参数.读取);
    }
    return 结果;
}
