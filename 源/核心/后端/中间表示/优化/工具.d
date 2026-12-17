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

private bool 匹配原语(const ref 中间模块 模块, const ref 指令 条,
    函数索引 钩子索引, string 键)
{
    if (条.操作 != 操作码.调用原始)
        return false;
    if (钩子索引 != 无函数)
        return 条.目标函数索引 == 钩子索引;
    return 是原语调用(模块, 条, 键);
}

/// 值函数开头的 GC 根序言结束下标；优化插入的指令不得破坏该边界。
uint 值序言结束索引(const ref 中间模块 模块, const ref 中间函数 函数)
{
    if (函数.模式 != 函数模式.值)
        return 0;
    const auto 表 = 函数.指令表;
    size_t i = 0;
    while (i < 表.length)
    {
        const ref 条 = 表[i];
        if (条.操作 == 操作码.取全局地址 || 条.操作 == 操作码.取槽地址)
        {
            if (i + 1 >= 表.length)
                break;
            const ref 后续 = 表[i + 1];
            const bool 是全局 = 条.操作 == 操作码.取全局地址;
            const 函数索引 目标索引 = 是全局
                ? 模块.运行库钩子.注册全局 : 模块.运行库钩子.作用域绑定;
            const string 目标键 = 是全局
                ? "运行库·注册全局" : "运行库·作用域绑定";
            if (!匹配原语(模块, 后续, 目标索引, 目标键) ||
                后续.参数槽位.length != 1 ||
                后续.参数槽位[0] != 条.结果槽位)
                break;
            i += 2;
            continue;
        }
        if (匹配原语(模块, 条, 模块.运行库钩子.作用域标记,
             "运行库·作用域标记"))
        {
            ++i;
            continue;
        }
        break;
    }
    return cast(uint) i;
}

/// 按优化前后的指令下标映射更新全部尾调用线索。
void 重映射尾调用线索(ref 中间函数 函数, const uint[] 旧到新)
{
    foreach (ref 线索; 函数.尾调用线索表)
    {
        if (线索.指令位置 >= 旧到新.length)
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的尾调用线索指令位置越界。");
        const uint 新位置 = 旧到新[线索.指令位置];
        if (新位置 == 无槽位)
            throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                "”的尾调用线索指向已删除指令。");
        线索.指令位置 = 新位置;
    }
}
