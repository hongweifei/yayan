module 降级.标量;

import 语言.语法树;
import 语言.类型;
import 后端.中间表示.基础;

string 取节点类型(const ref 节点 节点值)
{
    return 节点值.类型.length > 0 ? 规范类型名(节点值.类型) : 任意类型;
}

string 取声明类型(const ref 节点 节点值)
{
    if (节点值.类型.length > 0)
        return 规范类型名(节点值.类型);
    if (节点值.子.length == 0)
        return 任意类型;
    auto 子 = 节点值.子[0];
    if (子.类型.length > 0)
        return 规范类型名(子.类型);
    switch (子.类)
    {
        case 节点类.字面数: return 数值类型;
        case 节点类.字面文: return 文本类型;
        case 节点类.字面真伪: return 真伪类型;
        case 节点类.字面空: return 空类型;
        case 节点类.枚举字面: return 枚举类型;
        case 节点类.表字面: return 子.名 == 映射类型 ? 映射类型 : 表类型;
        default: return 任意类型;
    }
}

bool 是整数标量类型(string 类型)
{
    类型 = 规范类型名(类型);
    return 是定宽整数(类型) || 类型 == 地址类型;
}

bool 是无符号整数标量(string 类型)
{
    类型 = 规范类型名(类型);
    return 类型 == 地址类型 || 是无符号整数(类型);
}

uint 整数标量字节宽度(string 类型)
{
    类型 = 规范类型名(类型);
    if (类型 == 地址类型)
        return 8;
    auto 位宽 = 整数位宽(类型);
    return 位宽 == 0 ? 0 : 位宽 / 8;
}

private ulong 整型截断位(ulong 位, uint 位宽)
{
    if (位宽 >= 64)
        return 位;
    auto 掩 = (1UL << 位宽) - 1;
    return 位 & 掩;
}

/// 按定宽整数类型规范化机器字位模式：有符号类型按位宽符号扩展，无符号零扩展。
ulong 规范定宽位(ulong 位, string 类型)
{
    类型 = 规范类型名(类型);
    if (类型 == 地址类型)
        return 位;
    auto 位宽 = 整数位宽(类型);
    if (位宽 == 0 || 位宽 >= 64)
        return 位;
    位 = 整型截断位(位, 位宽);
    if (是有符号整数(类型) && ((位 >> (位宽 - 1)) & 1) != 0)
        位 |= ~((1UL << 位宽) - 1);
    return 位;
}

/// 把一个已按类型绑定的数值字面量写成原始机器字位模式。
ulong 原始字面量位(const ref 节点 节点值)
{
    if (节点值.类 == 节点类.字面真伪)
        return 节点值.布尔 ? 1 : 0;
    if (节点值.类 == 节点类.字面空)
        return 0;
    auto 类型 = 节点值.类型.length > 0 ? 规范类型名(节点值.类型) : 数值类型;
    return 原始字面量位按类型(节点值, 类型);
}

ulong 原始字面量位按类型(const ref 节点 节点值, string 类型)
{
    类型 = 规范类型名(类型);
    if (是定宽整数(类型))
    {
        ulong 值;
        if (节点值.类 == 节点类.字面真伪)
            值 = 节点值.布尔 ? 1 : 0;
        else if (节点值.类 == 节点类.字面空)
            值 = 0;
        else if (节点值.有整数值)
            值 = 节点值.整数值;
        else
            值 = cast(ulong) cast(long) 节点值.数;
        return 规范定宽位(值, 类型);
    }
    switch (类型)
    {
        case 地址类型:
            return 节点值.有整数值 ? 节点值.整数值 : cast(ulong) cast(long) 节点值.数;
        case 真伪类型:
            return 节点值.类 == 节点类.字面真伪
                ? (节点值.布尔 ? 1 : 0)
                : (节点值.数 != 0 || 节点值.有整数值 ? 1 : 0);
        case 数值类型:
            return 节点值.类 == 节点类.字面真伪 || 节点值.类 == 节点类.字面空
                ? (节点值.类 == 节点类.字面真伪 && 节点值.布尔 ? 1 : 0)
                : 双精度位模式(节点值.数);
        default:
            return 节点值.类 == 节点类.字面真伪 || 节点值.类 == 节点类.字面空
                ? (节点值.类 == 节点类.字面真伪 && 节点值.布尔 ? 1 : 0)
                : 双精度位模式(节点值.数);
    }
}

/// 值模式数值字面量的装箱载荷：整数族保存规范化位模式，数值保存双精度位。
ulong 装箱字面量载荷(const ref 节点 节点值)
{
    auto 类型 = 节点值.类型.length > 0 ? 规范类型名(节点值.类型) : 数值类型;
    return 装箱字面量载荷按类型(节点值, 类型);
}

ulong 装箱字面量载荷按类型(const ref 节点 节点值, string 类型)
{
    类型 = 规范类型名(类型);
    if (节点值.类 == 节点类.字面真伪)
        return 节点值.布尔 ? 1 : 0;
    if (节点值.类 == 节点类.字面空)
        return 0;
    if (是定宽整数(类型) || 类型 == 地址类型)
    {
        ulong 值;
        if (节点值.有整数值)
            值 = 节点值.整数值;
        else
            值 = cast(ulong) cast(long) 节点值.数;
        return 是定宽整数(类型) ? 规范定宽位(值, 类型) : 值;
    }
    if (类型 == 真伪类型)
        return 节点值.数 != 0 || 节点值.有整数值 ? 1 : 0;
    if (类型 == 裸指针类型)
        return 0;
    return 双精度位模式(节点值.数);
}

值标签 标量标签(string 类型)
{
    类型 = 规范类型名(类型);
    switch (类型)
    {
        case 空类型: return 值标签.空;
        case 数值类型: return 值标签.数值;
        case 八位有符号整数类型: return 值标签.八位有符号整数;
        case 八位无符号整数类型: return 值标签.字节;
        case 十六位有符号整数类型: return 值标签.十六位有符号整数;
        case 十六位无符号整数类型: return 值标签.十六位无符号整数;
        case 三十二位有符号整数类型: return 值标签.整数;
        case 三十二位无符号整数类型: return 值标签.三十二位无符号整数;
        case 六十四位有符号整数类型: return 值标签.长整数;
        case 六十四位无符号整数类型: return 值标签.六十四位无符号整数;
        case 地址类型: return 值标签.地址;
        case 真伪类型: return 值标签.真伪;
        case 文本类型: return 值标签.文本;
        case 裸指针类型: return 值标签.裸指针;
        default: return 值标签.数值;
    }
}

double 内置常量数值(string 名称)
{
    if (名称 == "圆周率")
        return 3.14159265358979323846;
    if (名称 == "自然常数")
        return 2.71828182845904523536;
    throw new Exception("未知数值内置常量“" ~ 名称 ~ "”。");
}

/// 降级期已求值的标量常量。文本保存 UTF-8 内容，引用处再登记到模块文本表。
struct 常量值
{
    bool 有效;
    值标签 标签 = 值标签.空;
    ulong 载荷;
    ulong 辅助;
    string 文本;
    string 类型;
}
