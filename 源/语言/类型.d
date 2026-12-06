module 语言.类型;

/// 雅言的渐进类型名称。未标注的名称使用“任意”类型。
immutable string 任意类型 = "任意";
immutable string 空类型 = "空";
immutable string 数类型 = "数";
immutable string 文类型 = "文";
immutable string 真伪类型 = "真伪";
immutable string 表类型 = "表";

immutable string[] 全部类型 = [
    数类型,
    文类型,
    真伪类型,
    表类型,
    空类型,
    任意类型
];

/// 判断一个名称是否为合法类型名。
bool 是类型名(string 名)
{
    foreach (类型; 全部类型)
    {
        if (名 == 类型)
            return true;
    }
    return false;
}

/// 判断源类型能否赋给目标类型。任意类型在静态检查中作为兼容类型。
bool 可赋值(string 目标, string 源)
{
    if (目标 == 任意类型 || 源 == 任意类型)
        return true;
    return 目标 == 源;
}

/// 判断类型是否允许参与数值运算。
bool 是数值类型(string 类型)
{
    return 类型 == 数类型 || 类型 == 任意类型;
}

/// 判断类型是否允许比较大小。
bool 可比较大小(string 类型)
{
    return 类型 == 数类型 || 类型 == 文类型 || 类型 == 任意类型;
}
