module 后端.中间表示.优化.常量求值;

import 后端.中间表示.基础 : 比较谓词, 内存宽度;
import 后端.中间表示.指令 : 操作码, 指令;

/// 64 位有符号语义的算术右移；位移量按 64 位计数掩码处理。
ulong 算术右移(ulong 值, uint 位)
{
    if (位 == 0)
        return 值;
    if ((值 & (1UL << 63)) == 0)
        return 值 >> 位;
    return (值 >> 位) | (~0UL << (64 - 位));
}

/// 按指令操作码与无符号标志折叠字二元运算；除零与最小有符号数除以负一返回 false。
bool 折叠字二元(const ref 指令 条, ulong 左, ulong 右, out ulong 结果)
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

/// 按指令谓词与无符号标志折叠字比较，结果为一或零。
bool 折叠比较(const ref 指令 条, ulong 左, ulong 右, out ulong 结果)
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

/// 按指令转换操作码与宽度折叠符号扩展、零扩展与截断。
bool 折叠转换(const ref 指令 条, ulong 源, out ulong 结果)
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
