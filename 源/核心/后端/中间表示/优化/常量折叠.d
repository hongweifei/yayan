module 后端.中间表示.优化.常量折叠;

import 后端.中间表示.基础 : 槽位号, 无槽位, 内存宽度, 比较谓词;
import 后端.中间表示.指令;
import 后端.中间表示.模块 : 中间模块, 中间函数;
import 后端.中间表示.分析.控制流 : 构建控制流图;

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

private ulong 算术右移(ulong 值, uint 位)
{
    if (位 == 0)
        return 值;
    if ((值 & (1UL << 63)) == 0)
        return 值 >> 位;
    return (值 >> 位) | (~0UL << (64 - 位));
}

private bool 折叠字二元(const ref 指令 条, ulong 左, ulong 右, out ulong 结果)
{
    switch (条.操作)
    {
        case 操作码.字加:
            结果 = 左 + 右;
            return true;
        case 操作码.字减:
            结果 = 左 - 右;
            return true;
        case 操作码.字乘:
            结果 = 左 * 右;
            return true;
        case 操作码.字除:
            if (条.无符号)
            {
                if (右 == 0)
                    return false;
                结果 = 左 / 右;
                return true;
            }
            else
            {
                const long 有左 = cast(long) 左;
                const long 有右 = cast(long) 右;
                if (有右 == 0 || (有左 == long.min && 有右 == -1))
                    return false;
                结果 = cast(ulong)(有左 / 有右);
                return true;
            }
        case 操作码.字余:
            if (条.无符号)
            {
                if (右 == 0)
                    return false;
                结果 = 左 % 右;
                return true;
            }
            else
            {
                const long 有左 = cast(long) 左;
                const long 有右 = cast(long) 右;
                if (有右 == 0 || (有左 == long.min && 有右 == -1))
                    return false;
                结果 = cast(ulong)(有左 % 有右);
                return true;
            }
        case 操作码.字按位与:
            结果 = 左 & 右;
            return true;
        case 操作码.字按位或:
            结果 = 左 | 右;
            return true;
        case 操作码.字按位异或:
            结果 = 左 ^ 右;
            return true;
        case 操作码.字左移:
            结果 = 左 << cast(uint)(右 & 63);
            return true;
        case 操作码.字右移:
            if (条.无符号)
                结果 = 左 >> cast(uint)(右 & 63);
            else
                结果 = 算术右移(左, cast(uint)(右 & 63));
            return true;
        default:
            return false;
    }
}

private bool 折叠比较(const ref 指令 条, ulong 左, ulong 右, out ulong 结果)
{
    int 比较;
    if (条.无符号)
    {
        if (左 < 右)
            比较 = -1;
        else if (左 > 右)
            比较 = 1;
        else
            比较 = 0;
    }
    else
    {
        const long 有左 = cast(long) 左;
        const long 有右 = cast(long) 右;
        if (有左 < 有右)
            比较 = -1;
        else if (有左 > 有右)
            比较 = 1;
        else
            比较 = 0;
    }
    bool 成立;
    switch (条.谓词)
    {
        case 比较谓词.等于: 成立 = 比较 == 0; break;
        case 比较谓词.不等于: 成立 = 比较 != 0; break;
        case 比较谓词.小于: 成立 = 比较 < 0; break;
        case 比较谓词.小于等于: 成立 = 比较 <= 0; break;
        case 比较谓词.大于: 成立 = 比较 > 0; break;
        case 比较谓词.大于等于: 成立 = 比较 >= 0; break;
        default: return false;
    }
    结果 = 成立 ? 1 : 0;
    return true;
}

private bool 折叠转换(const ref 指令 条, ulong 源, out ulong 结果)
{
    switch (条.操作)
    {
        case 操作码.符号扩展:
            switch (条.宽度)
            {
                case 内存宽度.一字节:
                    结果 = cast(ulong) cast(long) cast(byte) 源;
                    return true;
                case 内存宽度.二字节:
                    结果 = cast(ulong) cast(long) cast(short) 源;
                    return true;
                case 内存宽度.四字节:
                    结果 = cast(ulong) cast(long) cast(int) 源;
                    return true;
                case 内存宽度.八字节:
                    结果 = 源;
                    return true;
                default:
                    return false;
            }
        case 操作码.零扩展:
        case 操作码.截断:
            switch (条.宽度)
            {
                case 内存宽度.一字节:
                    结果 = 源 & 0xFFUL;
                    return true;
                case 内存宽度.二字节:
                    结果 = 源 & 0xFFFFUL;
                    return true;
                case 内存宽度.四字节:
                    结果 = 源 & 0xFFFF_FFFFUL;
                    return true;
                case 内存宽度.八字节:
                    结果 = 源;
                    return true;
                default:
                    return false;
            }
        default:
            return false;
    }
}

private bool 会改变内存或控制流(操作码 操作)
{
    const auto 模式 = 取操作码模式(操作);
    return 模式.是否写内存 || 模式.是否调用 ||
        模式.是否终止 || 模式.是否分支;
}

/// 在基本块内传播纯字常量并折叠可精确计算的整数指令；返回是否有指令被折叠。
/// 跨标号、分支、调用和内存写入点清空已知常量，不折叠浮点、内存、端口与装箱值操作。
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
