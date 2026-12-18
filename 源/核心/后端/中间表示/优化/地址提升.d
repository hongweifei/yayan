module 后端.中间表示.优化.地址提升;

import 后端.中间表示.基础 : 无槽位, 槽位类别;
import 后端.中间表示.指令 : 指令, 操作码;
import 后端.中间表示.模块 : 中间模块, 中间函数, 函数模式;
import 后端.中间表示.优化.工具 : 同步指令映射, 值序言结束索引;

/// 把值函数体内只定义一次的字槽地址计算移到 GC 序言之后，避免循环中重复求址。
/// 结果槽保持原槽号，调用参数与标签无需改写；所有地址计算均为无副作用纯字运算。
/// 地址计算已紧邻根序言连续排列时不重写指令表；返回是否实际移动了指令。
bool 提升地址计算(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.模式 != 函数模式.值 || 函数.指令表.length == 0)
            continue;
        const uint 序言止 = 值序言结束索引(模块, 函数);
        if (序言止 >= 函数.指令表.length)
            continue;
        auto 定义次数 = new uint[函数.槽位表.length];
        foreach (条; 函数.指令表)
        {
            if (条.结果槽位 != 无槽位 && 条.结果槽位 < 函数.槽位表.length)
                ++定义次数[条.结果槽位];
        }
        auto 旧表 = 函数.指令表;
        auto 提升 = new bool[旧表.length];
        指令[] 前缀;
        foreach (i; 序言止 .. 旧表.length)
        {
            const ref 条 = 旧表[i];
            if (条.操作 != 操作码.取槽地址 && 条.操作 != 操作码.取全局地址)
                continue;
            if (条.结果槽位 == 无槽位 || 条.结果槽位 >= 函数.槽位表.length)
                continue;
            if (函数.槽位表[条.结果槽位].类别 != 槽位类别.字)
                continue;
            if (定义次数[条.结果槽位] != 1)
                continue;
            提升[i] = true;
            前缀 ~= 旧表[i];
        }
        if (前缀.length == 0)
            continue;
        // 仅当提升项前还存在未提升指令时才发生实际移动。
        size_t 提升序号 = 0;
        bool 有移动 = false;
        foreach (i; 序言止 .. 旧表.length)
        {
            if (!提升[i])
                continue;
            if (cast(size_t) 序言止 + 提升序号 != i)
                有移动 = true;
            ++提升序号;
        }
        if (!有移动)
            continue;
        指令[] 新表;
        新表 ~= 旧表[0 .. 序言止];
        新表 ~= 前缀;
        auto 旧到新 = new uint[旧表.length];
        foreach (i; 0 .. 序言止)
            旧到新[i] = cast(uint) i;
        foreach (i; 序言止 .. 旧表.length)
        {
            if (提升[i])
            {
                旧到新[i] = 无槽位;
                continue;
            }
            旧到新[i] = cast(uint) 新表.length;
            新表 ~= 旧表[i];
        }
        同步指令映射(函数, 旧到新, cast(uint) 新表.length, false);
        函数.指令表 = 新表;
        任意变化 = true;
    }
    return 任意变化;
}
