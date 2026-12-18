module 后端.中间表示.优化.快速值运算.契约角色;

import 后端.中间表示.基础 : 函数索引, 无槽位, 无函数, 比较谓词, 值标签;
import 后端.中间表示.指令 : 操作码;
import 后端.中间表示.模块 : 中间模块, 函数模式, 查找函数索引;

package enum 快速角色 : ubyte
{
    无,
    加,
    减,
    乘,
    等于,
    不等于,
    小于,
    小于等于,
    大于,
    大于等于
}

/// 快速路径只展开数值（标签 1）与旧三十二位/六十四位有符号整数（标签 2、8）。
/// 八位无符号整数（标签 3）已独立为定宽类型，地址（9）、其余定宽整数（10..14）
/// 与裸指针（15）都不进入旧路径，统一回退运行库调用；容器、文本、真伪及错误记录
/// 同样按非快速标签保守回退。
package immutable(ulong) 标签空 = cast(ulong) 值标签.空;
package immutable(ulong) 标签数值 = cast(ulong) 值标签.数值;
package immutable(ulong) 标签整数 = cast(ulong) 值标签.整数;
package immutable(ulong) 标签真伪 = cast(ulong) 值标签.真伪;
package immutable(ulong) 标签长整数 = cast(ulong) 值标签.长整数;

package bool 是快速整数标签(值标签 标签)
{
    return 标签 == 值标签.整数 || 标签 == 值标签.长整数;
}

package immutable(ulong)[] 算术常量 = [
    标签数值, 标签整数, 标签长整数
];
package immutable(ulong)[] 比较常量 = [
    标签数值, 标签整数, 标签真伪, 标签长整数
];
package immutable(ulong)[] 闭比较常量 = [
    标签空, 标签数值, 标签整数, 标签真伪, 标签长整数
];

package immutable(ulong)[] 常量需求(快速角色 角色)
{
    switch (角色)
    {
        case 快速角色.加:
        case 快速角色.减:
        case 快速角色.乘:
            return 算术常量;
        case 快速角色.小于等于:
        case 快速角色.大于等于:
            return 闭比较常量;
        case 快速角色.等于:
        case 快速角色.不等于:
        case 快速角色.小于:
        case 快速角色.大于:
            return 比较常量;
        default:
            return null;
    }
}

package bool 是算术(快速角色 角色)
{
    return 角色 == 快速角色.加 || 角色 == 快速角色.减 || 角色 == 快速角色.乘;
}

package 操作码 浮点操作(快速角色 角色)
{
    switch (角色)
    {
        case 快速角色.加: return 操作码.浮点加;
        case 快速角色.减: return 操作码.浮点减;
        case 快速角色.乘: return 操作码.浮点乘;
        default: throw new Exception("优化模块：非算术快速角色没有浮点操作码。");
    }
}

package 操作码 字操作(快速角色 角色)
{
    switch (角色)
    {
        case 快速角色.加: return 操作码.字加;
        case 快速角色.减: return 操作码.字减;
        case 快速角色.乘: return 操作码.字乘;
        default: throw new Exception("优化模块：非算术快速角色没有字操作码。");
    }
}

package 比较谓词 角色谓词(快速角色 角色)
{
    switch (角色)
    {
        case 快速角色.等于: return 比较谓词.等于;
        case 快速角色.不等于: return 比较谓词.不等于;
        case 快速角色.小于: return 比较谓词.小于;
        case 快速角色.小于等于: return 比较谓词.小于等于;
        case 快速角色.大于: return 比较谓词.大于;
        case 快速角色.大于等于: return 比较谓词.大于等于;
        default: throw new Exception("优化模块：非比较快速角色没有比较谓词。");
    }
}

package void 登记角色(ref 快速角色[函数索引] 角色表, const ref 中间模块 模块,
    string 函数键, 快速角色 角色)
{
    if (函数键.length == 0)
        return;
    const int 索引 = 查找函数索引(模块, 函数键);
    if (索引 < 0)
        return;
    const ref 目标 = 模块.函数表[cast(size_t) 索引];
    if (目标.模式 != 函数模式.原始 || 目标.参数槽位.length != 3 ||
        目标.返回槽位 != 无槽位)
        return;
    const 函数索引 索引值 = cast(函数索引) 索引;
    if (索引值 in 角色表)
        角色表[索引值] = 快速角色.无;
    else
        角色表[索引值] = 角色;
}
