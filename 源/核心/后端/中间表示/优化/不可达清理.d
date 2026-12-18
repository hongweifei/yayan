module 后端.中间表示.优化.不可达清理;

import std.conv : to;

import 后端.中间表示.基础 : 标号号, 无槽位, 无标号;
import 后端.中间表示.指令 : 指令, 操作码;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 构建控制流图, 指令可达;
import 后端.中间表示.优化.工具 : 同步指令映射;

/// 删除控制流图中不可达基本块的全部指令并同步根序言边界与尾调用线索。
/// 可达块内原有跳转目标必须仍然存在；没有不可达指令时返回 false。
bool 不可达清理模块(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        auto 旧到新 = new uint[函数.指令表.length];
        指令[] 新表;
        bool 有删除 = false;
        foreach (i, 条; 函数.指令表)
        {
            if (cast(uint) i >= 函数.根序言长度 &&
                !指令可达(控制流, cast(uint) i))
            {
                旧到新[i] = 无槽位;
                有删除 = true;
                continue;
            }
            旧到新[i] = cast(uint) 新表.length;
            新表 ~= 条;
        }
        if (!有删除)
            continue;

        bool[标号号] 标号集合;
        foreach (条; 新表)
        {
            if (条.操作 == 操作码.标号)
                标号集合[条.目标标号] = true;
        }
        foreach (i, 条; 新表)
        {
            if (条.操作 != 操作码.跳转 && 条.操作 != 操作码.条件真跳转 &&
                条.操作 != 操作码.条件假跳转)
                continue;
            if (条.目标标号 == 无标号 || 条.目标标号 !in 标号集合)
                throw new Exception("优化模块：函数“" ~ 函数.函数键 ~
                    "”可达指令 " ~ to!string(i) ~ " 的跳转目标 " ~
                    to!string(条.目标标号) ~ " 在清理后丢失。");
        }
        同步指令映射(函数, 旧到新, cast(uint) 新表.length, true);
        函数.指令表 = 新表;
        任意变化 = true;
    }
    return 任意变化;
}
