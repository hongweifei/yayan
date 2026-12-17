module 降级.标量;

import 语言.语法树;
import 语言.类型;
import 后端.中间表示.基础;

string 取节点类型(const ref 节点 节点值)
{
    return 节点值.类型.length > 0 ? 节点值.类型 : 任意类型;
}

string 取声明类型(const ref 节点 节点值)
{
    if (节点值.类型.length > 0)
        return 节点值.类型;
    if (节点值.子.length == 0)
        return 任意类型;
    auto 子 = 节点值.子[0];
    if (子.类型.length > 0)
        return 子.类型;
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
    return 类型 == 整数类型 || 类型 == 字节类型 ||
        类型 == 长整数类型 || 类型 == 地址类型;
}

值标签 标量标签(string 类型)
{
    switch (类型)
    {
        case 数值类型: return 值标签.数值;
        case 整数类型: return 值标签.整数;
        case 字节类型: return 值标签.字节;
        case 长整数类型: return 值标签.长整数;
        case 地址类型: return 值标签.地址;
        case 真伪类型: return 值标签.真伪;
        case 空类型: return 值标签.空;
        default: return 值标签.数值;
    }
}

/// 把一个已按类型绑定的数值字面量写成原始机器字位模式。
ulong 原始字面量位(const ref 节点 节点值)
{
    if (节点值.类 == 节点类.字面真伪)
        return 节点值.布尔 ? 1 : 0;
    if (节点值.类 == 节点类.字面空)
        return 0;
    auto 类型 = 节点值.类型.length > 0 ? 节点值.类型 : 数值类型;
    return 原始字面量位按类型(节点值, 类型);
}

ulong 原始字面量位按类型(const ref 节点 节点值, string 类型)
{
    switch (类型)
    {
        case 整数类型:
            return cast(ulong) cast(long) cast(int)
                (节点值.有整数值 ? cast(long) 节点值.整数值 : cast(long) 节点值.数);
        case 字节类型:
            return cast(ulong) cast(ubyte)
                (节点值.有整数值 ? cast(long) 节点值.整数值 : cast(long) 节点值.数);
        case 长整数类型:
            return 节点值.有整数值 ? 节点值.整数值 : cast(ulong) cast(long) 节点值.数;
        case 地址类型:
            return 节点值.有整数值 ? 节点值.整数值 : cast(ulong) 节点值.数;
        case 真伪类型:
            return 节点值.数 != 0 || 节点值.有整数值 ? 1 : 0;
        default:
            return 双精度位模式(节点值.数);
    }
}

/// 值模式数值字面量的装箱载荷：整数族保存符号扩展或位模式，数值保存双精度位。
ulong 装箱字面量载荷(const ref 节点 节点值)
{
    auto 类型 = 节点值.类型.length > 0 ? 节点值.类型 : 数值类型;
    return 装箱字面量载荷按类型(节点值, 类型);
}

ulong 装箱字面量载荷按类型(const ref 节点 节点值, string 类型)
{
    switch (类型)
    {
        case 整数类型:
            return cast(ulong) cast(long) cast(int)
                (节点值.有整数值 ? cast(long) 节点值.整数值 : cast(long) 节点值.数);
        case 字节类型:
            return cast(ulong) cast(ubyte)
                (节点值.有整数值 ? cast(long) 节点值.整数值 : cast(long) 节点值.数);
        case 长整数类型:
            return 节点值.有整数值 ? 节点值.整数值 : cast(ulong) cast(long) 节点值.数;
        case 地址类型:
            return 节点值.有整数值 ? 节点值.整数值 : cast(ulong) 节点值.数;
        default:
            return 双精度位模式(节点值.数);
    }
}

double 内置常量数值(string 名称)
{
    if (名称 == "圆周率")
        return 3.14159265358979323846;
    return 2.71828182845904523536;
}
