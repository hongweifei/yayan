module 后端.中间表示.优化.快速值运算.值跟踪;

import 后端.中间表示.基础 : 槽位号, 无槽位, 槽位类别, 值标签, 双精度位模式;
import 后端.中间表示.指令 : 指令, 操作码;
import 后端.中间表示.模块 : 中间函数;


package enum 值描述类别 : ubyte
{
    未知,
    已知标签,
    已知字面
}

package struct 值描述
{
    值描述类别 类别;
    值标签 标签;
    ulong 载荷;
}

package enum 地址来源类别 : ubyte
{
    未知,
    值槽,
    全局
}

package struct 地址描述
{
    地址来源类别 类别;
    uint 索引;
}

package bool 是可快速标签(值标签 标签)
{
    return 标签 == 值标签.数值 || 标签 == 值标签.整数 ||
        标签 == 值标签.字节 || 标签 == 值标签.长整数;
}

package bool 是已知非快速标签(const ref 值描述 描述)
{
    return 描述.类别 != 值描述类别.未知 && !是可快速标签(描述.标签);
}

package ulong 数值字面位(const ref 值描述 描述)
{
    switch (描述.标签)
    {
        case 值标签.数值:
            return 描述.载荷;
        case 值标签.整数:
        case 值标签.长整数:
            return 双精度位模式(cast(double) cast(long) 描述.载荷);
        case 值标签.字节:
            return 双精度位模式(cast(double)(描述.载荷 & 0xFFUL));
        default:
            return 0;
    }
}

package 值描述 取参数描述(uint 槽, const ref 地址描述[uint] 地址表,
    const ref 值描述[uint] 值表)
{
    auto 地址位置 = 槽 in 地址表;
    if (地址位置 is null || 地址位置.类别 != 地址来源类别.值槽)
        return 值描述.init;
    auto 值位置 = 地址位置.索引 in 值表;
    if (值位置 is null)
        return 值描述.init;
    return *值位置;
}
package void 重置值描述(ref 值描述[uint] 值表, const ref 值描述[uint] 永久字面)
{
    值表 = null;
    foreach (键, 描述; 永久字面)
        值表[键] = 描述;
}

package 值描述 字面初始化描述(const ref 指令 条)
{
    值描述 描述;
    switch (条.操作)
    {
        case 操作码.值置标签:
            if (条.源槽位 != 无槽位)
                return 描述;
            描述.类别 = 值描述类别.已知字面;
            描述.标签 = 条.标签;
            描述.载荷 = 条.立即字;
            return 描述;
        case 操作码.值置文:
            描述.类别 = 值描述类别.已知标签;
            描述.标签 = 值标签.文本;
            return 描述;
        case 操作码.值置真伪:
            描述.类别 = 值描述类别.已知字面;
            描述.标签 = 值标签.真伪;
            描述.载荷 = 条.立即字;
            return 描述;
        case 操作码.值置空:
            描述.类别 = 值描述类别.已知标签;
            描述.标签 = 值标签.空;
            return 描述;
        default:
            return 描述;
    }
}

/// 跟踪同一基本块内字面量及其地址来源，供选择性展开使用；跨标号与调用恢复为永久字面。
package void 更新描述(const ref 指令 条, const ref 中间函数 函数,
    const ref 值描述[uint] 永久字面,
    ref 地址描述[uint] 地址表, ref 值描述[uint] 值表)
{
    switch (条.操作)
    {
        case 操作码.标号:
            地址表 = null;
            重置值描述(值表, 永久字面);
            return;
        case 操作码.取槽地址:
            if (条.结果槽位 != 无槽位)
            {
                地址描述 描述;
                描述.类别 = 地址来源类别.值槽;
                描述.索引 = 条.源槽位;
                地址表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.取全局地址:
            if (条.结果槽位 != 无槽位)
            {
                地址描述 描述;
                描述.类别 = 地址来源类别.全局;
                描述.索引 = 条.全局索引;
                地址表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.复制字:
            if (条.结果槽位 != 无槽位)
            {
                auto 位置 = 条.源槽位 in 地址表;
                if (位置 !is null)
                    地址表[条.结果槽位] = *位置;
                else if (条.结果槽位 in 地址表)
                    地址表.remove(条.结果槽位);
            }
            return;
        case 操作码.值置标签:
            if (条.结果槽位 < 函数.槽位表.length &&
                函数.槽位表[条.结果槽位].类别 == 槽位类别.值)
            {
                值描述 描述;
                描述.标签 = 条.标签;
                if (条.源槽位 == 无槽位)
                {
                    描述.类别 = 值描述类别.已知字面;
                    描述.载荷 = 条.立即字;
                }
                else
                    描述.类别 = 值描述类别.已知标签;
                值表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.值置文:
            if (条.结果槽位 < 函数.槽位表.length)
            {
                值描述 描述;
                描述.类别 = 值描述类别.已知标签;
                描述.标签 = 值标签.文本;
                值表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.值置真伪:
            if (条.结果槽位 < 函数.槽位表.length)
            {
                值描述 描述;
                描述.类别 = 值描述类别.已知字面;
                描述.标签 = 值标签.真伪;
                描述.载荷 = 条.立即字;
                值表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.值置空:
            if (条.结果槽位 < 函数.槽位表.length)
            {
                值描述 描述;
                描述.类别 = 值描述类别.已知标签;
                描述.标签 = 值标签.空;
                值表[条.结果槽位] = 描述;
            }
            return;
        case 操作码.值搬运:
            if (条.结果槽位 < 函数.槽位表.length &&
                函数.槽位表[条.结果槽位].类别 == 槽位类别.值)
            {
                auto 位置 = 条.源槽位 in 值表;
                if (位置 !is null)
                    值表[条.结果槽位] = *位置;
                else if (条.结果槽位 in 值表)
                    值表.remove(条.结果槽位);
            }
            return;
        case 操作码.写内存:
        case 操作码.调用原始:
        case 操作码.调用值:
        case 操作码.调用外部:
        case 操作码.系统调用:
            地址表 = null;
            重置值描述(值表, 永久字面);
            return;
        default:
            if (条.结果槽位 != 无槽位 && 条.结果槽位 < 函数.槽位表.length)
            {
                if (函数.槽位表[条.结果槽位].类别 == 槽位类别.值)
                {
                    if (条.结果槽位 in 值表)
                        值表.remove(条.结果槽位);
                }
                else if (条.结果槽位 in 地址表)
                    地址表.remove(条.结果槽位);
            }
            return;
    }
}
