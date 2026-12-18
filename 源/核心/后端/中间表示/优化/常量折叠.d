module 后端.中间表示.优化.常量折叠;

import 后端.中间表示.基础 : 槽位号, 无槽位;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 构建控制流图;
import 后端.中间表示.优化.常量求值 : 折叠字二元, 折叠比较, 折叠转换;

private bool 取已知(const ref ulong[uint] 已知, uint 槽, out ulong 值)
{
    auto 位置 = 槽 in 已知;
    if (位置 is null)
        return false;
    值 = *位置;
    return true;
}

private void 删除已知(ref ulong[uint] 已知, uint 槽)
{
    if (槽 in 已知)
        已知.remove(槽);
}

private bool 会改变内存或控制流(操作码 操作)
{
    const auto 模式 = 取操作码模式(操作);
    return 模式.是否写内存 || 模式.是否调用 ||
        模式.是否终止 || 模式.是否分支;
}

/// 在基本块内传播纯字常量并折叠可精确计算的整数指令；返回是否有指令被折叠。
/// 跨标号、分支、调用和内存写入点清空已知常量，不折叠浮点、内存、端口与装箱值操作。
/// 根序言前缀内的指令保持不变且清空跨边界常量状态。
bool 常量折叠模块(ref 中间模块 模块)
{
    bool 有变化 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.指令表.length == 0)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        foreach (const ref 块; 控制流.块)
        {
            if (块.起始 >= 块.结束)
                continue;
            ulong[uint] 已知;
            foreach (i; 块.起始 .. 块.结束)
            {
                if (i < 函数.根序言长度)
                {
                    已知 = null;
                    continue;
                }
                ref 条 = 函数.指令表[i];
                const 操作码 操作 = 条.操作;
                if (操作 == 操作码.标号)
                {
                    已知 = null;
                    continue;
                }

                bool 已折叠 = false;
                ulong 结果值 = 0;
                switch (操作)
                {
                    case 操作码.复制字:
                    {
                        ulong 源值;
                        if (取已知(已知, 条.源槽位, 源值))
                        {
                            结果值 = 源值;
                            已折叠 = true;
                        }
                        break;
                    }
                    case 操作码.字加:
                    case 操作码.字减:
                    case 操作码.字乘:
                    case 操作码.字除:
                    case 操作码.字余:
                    case 操作码.字按位与:
                    case 操作码.字按位或:
                    case 操作码.字按位异或:
                    case 操作码.字左移:
                    case 操作码.字右移:
                    {
                        ulong 左值;
                        ulong 右值;
                        if (取已知(已知, 条.源槽位, 左值) &&
                            取已知(已知, 条.次槽位, 右值) &&
                            折叠字二元(条, 左值, 右值, 结果值))
                            已折叠 = true;
                        break;
                    }
                    case 操作码.字取反:
                    {
                        ulong 源值;
                        if (取已知(已知, 条.源槽位, 源值))
                        {
                            结果值 = ~源值;
                            已折叠 = true;
                        }
                        break;
                    }
                    case 操作码.字比较:
                    {
                        ulong 左值;
                        ulong 右值;
                        if (取已知(已知, 条.源槽位, 左值) &&
                            取已知(已知, 条.次槽位, 右值) &&
                            折叠比较(条, 左值, 右值, 结果值))
                            已折叠 = true;
                        break;
                    }
                    case 操作码.符号扩展:
                    case 操作码.零扩展:
                    case 操作码.截断:
                    {
                        ulong 源值;
                        if (取已知(已知, 条.源槽位, 源值) &&
                            折叠转换(条, 源值, 结果值))
                            已折叠 = true;
                        break;
                    }
                    default:
                        break;
                }

                if (已折叠)
                {
                    auto 新条 = 指令.立即数(条.结果槽位, 结果值);
                    新条.行 = 条.行;
                    新条.列 = 条.列;
                    新条.文件 = 条.文件;
                    条 = 新条;
                    已知[条.结果槽位] = 结果值;
                    有变化 = true;
                }
                else if (操作 == 操作码.立即数)
                {
                    已知[条.结果槽位] = 条.立即字;
                }
                else if (条.结果槽位 != 无槽位)
                {
                    删除已知(已知, 条.结果槽位);
                }

                if (会改变内存或控制流(操作))
                    已知 = null;
            }
        }
    }
    return 有变化;
}
