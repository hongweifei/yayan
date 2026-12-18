module 后端.中间表示.优化.工具;

import std.conv : to;

import 后端.中间表示.基础 : 标号号, 函数索引, 无槽位, 无标号, 无函数;
import 后端.中间表示.指令 : 指令, 操作码;
import 后端.中间表示.模块 : 中间模块, 中间函数, 函数模式, 尾调用线索;

string 模块称呼(const ref 中间模块 模块)
{
    if (模块.名称.length > 0)
        return 模块.名称;
    if (模块.源文件.length > 0)
        return 模块.源文件;
    return "未命名模块";
}

/// 从函数已有标号之后开始分配新标号，避免与已有跳转或标号目标冲突。
struct 标号分配器
{
    ulong 下一个 = 1;

    static 标号分配器 创建(const ref 中间函数 函数)
    {
        标号分配器 器;
        foreach (条; 函数.指令表)
        {
            if (条.目标标号 == 无标号)
                continue;
            const ulong 值 = cast(ulong) 条.目标标号;
            if (值 >= 器.下一个)
                器.下一个 = 值 + 1;
        }
        return 器;
    }

    bool 可分配(uint 数量) const
    {
        return 下一个 + cast(ulong) 数量 <= cast(ulong) 无标号;
    }

    标号号 新标号()
    {
        if (下一个 >= cast(ulong) 无标号)
            throw new Exception("优化模块：标号编号已用尽。");
        return cast(标号号) 下一个++;
    }
}

/// 判断指令是否为指定函数键的运行库原始调用。
bool 是原语调用(const ref 中间模块 模块, const ref 指令 条, string 键)
{
    if (条.操作 != 操作码.调用原始)
        return false;
    if (条.目标函数索引 != 无函数 && 条.目标函数索引 < 模块.函数表.length)
        return 模块.函数表[条.目标函数索引].函数键 == 键;
    return 条.未链接函数键 == 键;
}

/// 值函数开头的 GC 根序言结束下标；直接读取降级器记录的显式边界，默认零。
uint 值序言结束索引(const ref 中间函数 函数)
{
    if (函数.根序言长度 > 函数.指令表.length)
        throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
            "”的根序言长度 " ~ to!string(函数.根序言长度) ~ " 越界。");
    return 函数.根序言长度;
}

uint 值序言结束索引(const ref 中间模块 模块, const ref 中间函数 函数)
{
    return 值序言结束索引(函数);
}

/// 按优化前后的指令下标映射更新全部尾调用线索；指向已删除指令时抛出异常。
void 重映射尾调用线索(ref 中间函数 函数, const uint[] 旧到新)
{
    重映射尾调用线索允许删除(函数, 旧到新, false);
}

/// 按指令下标映射更新尾调用线索；允许删除指向已删除指令的不可达线索。
void 重映射尾调用线索允许删除(ref 中间函数 函数, const uint[] 旧到新,
    bool 删除无效 = true)
{
    尾调用线索[] 保留;
    foreach (ref 线索; 函数.尾调用线索表)
    {
        if (线索.指令位置 >= 旧到新.length)
        {
            if (删除无效)
                continue;
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的尾调用线索指令位置越界。");
        }
        const uint 新位置 = 旧到新[线索.指令位置];
        if (新位置 == 无槽位)
        {
            if (删除无效)
                continue;
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的尾调用线索指向已删除指令。");
        }
        线索.指令位置 = 新位置;
        保留 ~= 线索;
    }
    函数.尾调用线索表 = 保留;
}

/// 同步一次指令表变更：校验并调整根序言边界，同时重映射或清理尾调用线索。
/// 根序言内指令必须全部保留且顺序不变，新边界取保留前缀最后一条的新下标加一。
void 同步指令映射(ref 中间函数 函数, const uint[] 旧到新, uint 新指令数,
    bool 删除无效尾线索 = false)
{
    if (旧到新.length != 函数.指令表.length)
        throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
            "”的指令映射长度 " ~ to!string(旧到新.length) ~
            " 与旧指令表长度 " ~ to!string(函数.指令表.length) ~ " 不符。");
    foreach (位置; 旧到新)
    {
        if (位置 != 无槽位 && 位置 >= 新指令数)
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的指令映射目标 " ~ to!string(位置) ~ " 越界。");
    }
    const uint 旧根序言 = 函数.根序言长度;
    if (旧根序言 > 旧到新.length)
        throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
            "”的根序言长度 " ~ to!string(旧根序言) ~ " 超过旧指令表长度。");
    uint 新根序言 = 0;
    if (旧根序言 > 0)
    {
        uint 最后位置 = 0;
        foreach (i; 0 .. 旧根序言)
        {
            const uint 新位置 = 旧到新[i];
            if (新位置 == 无槽位)
                throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                    "”的根序言指令不允许删除（旧位置 " ~ to!string(i) ~ "）。");
            if (i > 0 && 新位置 <= 最后位置)
                throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                    "”的根序言映射未保持顺序。");
            最后位置 = 新位置;
        }
        新根序言 = 最后位置 + 1;
        if (新根序言 > 新指令数)
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的新根序言长度 " ~ to!string(新根序言) ~ " 越界。");
    }
    重映射尾调用线索允许删除(函数, 旧到新, 删除无效尾线索);
    函数.根序言长度 = 新根序言;
}

alias 同步指令表元数据 = 同步指令映射;
