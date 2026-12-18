module 后端.中间表示.优化.死代码消除;

import 后端.中间表示.基础 : 槽位号, 无槽位;
import 后端.中间表示.指令 : 指令, 操作码, 可删除操作码, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 构建控制流图;
import 后端.中间表示.分析.活跃性 : 分析活跃性;
import 后端.中间表示.优化.工具 : 同步指令映射;

/// 纯字运算中除零或最小有符号数除以负一会产生陷阱，保守地不删除除法与取余。
private bool 可安全删除(const ref 指令 条)
{
    if (!可删除操作码(条.操作))
        return false;
    // 普通原始调用（包括错误检查、取错误与清理）始终有副作用，绝不按死代码删除。
    const auto 模式 = 取操作码模式(条.操作);
    if (模式.是否调用 || 模式.是否写内存 || 模式.是否分支 || 模式.是否终止)
        return false;
    switch (条.操作)
    {
        case 操作码.字除:
        case 操作码.字余:
            return false;
        default:
            return true;
    }
}

/// 基于控制流与真实指令后活跃性删除结果未活跃的纯字指令，迭代到不动点。
/// 保留标签、分支、调用、内存操作、装箱值写操作与可能触发陷阱的指令；
/// 被取地址槽由活跃性分析标记为保守活跃。返回是否删除了指令。
bool 消除死代码(ref 中间模块 模块)
{
    bool 任意变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        while (true)
        {
            const auto 控制流 = 构建控制流图(函数);
            const auto 活跃 = 分析活跃性(函数, 控制流);
            const uint 序言止 = 函数.根序言长度;
            auto 旧表 = 函数.指令表;
            指令[] 新表;
            auto 旧到新 = new uint[旧表.length];
            bool 本轮变化 = false;
            foreach (i, 条; 旧表)
            {
                bool 删除 = false;
                if (cast(uint) i >= 序言止 && 可安全删除(条) &&
                    条.结果槽位 != 无槽位 &&
                    条.结果槽位 < 活跃.槽位数 &&
                    !活跃.指令后活跃[i][条.结果槽位])
                    删除 = true;
                if (删除)
                {
                    旧到新[i] = 无槽位;
                    本轮变化 = true;
                    任意变化 = true;
                    continue;
                }
                旧到新[i] = cast(uint) 新表.length;
                新表 ~= 旧表[i];
            }
            if (!本轮变化)
                break;
            同步指令映射(函数, 旧到新, cast(uint) 新表.length, false);
            函数.指令表 = 新表;
        }
    }
    return 任意变化;
}
