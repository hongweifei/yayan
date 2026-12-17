module 后端.中间表示.标量类型;

/// 外部 ABI 与机器字层面使用的标量类型。
/// 任意表示语言层未标注类型，在 ABI 中按机器整数类处理。
enum 标量类型 : ubyte
{
    空,
    真伪,
    字节,
    整数,
    长整数,
    数值,
    地址,
    任意
}

/// 返回标量类型的规范中文名称。
string 标量类型名称(标量类型 类型)
{
    switch (类型)
    {
        case 标量类型.空: return "空";
        case 标量类型.真伪: return "真伪";
        case 标量类型.字节: return "字节";
        case 标量类型.整数: return "整数";
        case 标量类型.长整数: return "长整数";
        case 标量类型.数值: return "数值";
        case 标量类型.地址: return "地址";
        case 标量类型.任意: return "任意";
        default: return "未知标量类型";
    }
}

/// 判断标量类型是否属于枚举定义的有效取值。
bool 是有效标量类型(标量类型 类型)
{
    switch (类型)
    {
        case 标量类型.空:
        case 标量类型.真伪:
        case 标量类型.字节:
        case 标量类型.整数:
        case 标量类型.长整数:
        case 标量类型.数值:
        case 标量类型.地址:
        case 标量类型.任意:
            return true;
        default:
            return false;
    }
}

/// 数值标量对应双精度浮点机器类。
bool 是浮点标量(标量类型 类型)
{
    return 类型 == 标量类型.数值;
}

/// 机器整数标量；地址按整数寻址类一并归入。
bool 是整数标量(标量类型 类型)
{
    return 类型 == 标量类型.字节 || 类型 == 标量类型.整数 ||
        类型 == 标量类型.长整数 || 类型 == 标量类型.地址;
}

/// 地址标量。
bool 是地址标量(标量类型 类型)
{
    return 类型 == 标量类型.地址;
}

/// 无返回值标量。
bool 是空标量(标量类型 类型)
{
    return 类型 == 标量类型.空;
}

/// 把语言类型字符串解析为 ABI 标量类型。
/// 空字符串、任意及未知名称统一解析为任意；已知标量名称一一对应。
标量类型 解析标量类型(string 类型名)
{
    switch (类型名)
    {
        case "空": return 标量类型.空;
        case "真伪": return 标量类型.真伪;
        case "字节": return 标量类型.字节;
        case "整数": return 标量类型.整数;
        case "长整数": return 标量类型.长整数;
        case "数值": return 标量类型.数值;
        case "地址": return 标量类型.地址;
        default: return 标量类型.任意;
    }
}
