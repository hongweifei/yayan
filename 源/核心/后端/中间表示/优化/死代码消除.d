module 后端.中间表示.优化.死代码消除;

import 后端.中间表示.基础 : 槽位号, 无槽位;
import 后端.中间表示.指令;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.优化.工具 : 重映射尾调用线索;

/// 纯字运算中除零或最小有符号数除以负一会产生陷阱，保守地不删除除法与取余。
private bool 可安全删除(const ref 指令 条)
{
    if (!可删除操作码(条.操作))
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

private void 标记读取(ref bool[] 被读, 槽位号 槽, size_t 槽位数)
{
    if (槽 != 无槽位 && 槽 < 槽位数)
        被读[槽] = true;
}

/// 删除结果槽位在整个函数中均未被读取的纯指令；迭代到不动点，
/// 同步重映射尾调用线索位置，保留全部标签、分支、调用与副作用指令。
void 消除死代码(ref 中间模块 模块)
{
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        bool 有变化 = true;
        while (有变化)
        {
            有变化 = false;
            auto 被读 = new bool[函数.槽位表.length];
            foreach (条; 函数.指令表)
            {
                标记读取(被读, 条.源槽位, 函数.槽位表.length);
                标记读取(被读, 条.次槽位, 函数.槽位表.length);
                foreach (槽; 条.参数槽位)
                    标记读取(被读, 槽, 函数.槽位表.length);
            }

            指令[] 新表;
            auto 映射 = new uint[函数.指令表.length];
            foreach (i, 条; 函数.指令表)
            {
                bool 删除 = 可安全删除(条) && 条.结果槽位 != 无槽位 &&
                    条.结果槽位 < 函数.槽位表.length &&
                    !被读[条.结果槽位];
                if (删除)
                {
                    映射[i] = 无槽位;
                    有变化 = true;
                    continue;
                }
                映射[i] = cast(uint) 新表.length;
                新表 ~= 条;
            }
            if (!有变化)
                break;
            重映射尾调用线索(函数, 映射);
            函数.指令表 = 新表;
        }
    }
}
