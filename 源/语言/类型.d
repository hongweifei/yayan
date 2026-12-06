module 语言.类型;

/// 雅言的渐进类型名称。未标注的名称使用“任意”类型。
immutable string 任意类型 = "任意";
immutable string 空类型 = "空";
immutable string 数类型 = "数";
immutable string 整数类型 = "整数";
immutable string 字节类型 = "字节";
immutable string 文类型 = "文";
immutable string 真伪类型 = "真伪";
immutable string 表类型 = "表";
immutable string 记录类型 = "记录";
immutable string 映射类型 = "映射";
immutable string 枚举类型 = "枚举";

immutable string[] 全部类型 = [
    数类型,
    整数类型,
    字节类型,
    文类型,
    真伪类型,
    表类型,
    记录类型,
    映射类型,
    枚举类型,
    空类型,
    任意类型
];

/// 整数与字节的取值边界。类型检查器与语言规范共用这组常量。
enum double 整数下界 = -2_147_483_648.0;
enum double 整数上界 = 2_147_483_647.0;
enum double 字节上界 = 255.0;

/// 判断一个名称是否为合法类型名。
bool 是类型名(string 名)
{
    foreach (类型; 全部类型)
    {
        if (名 == 类型)
            return true;
    }
    return 是表类型(名);
}

/// 判断类型是否为表，包括携带元素类型的表。
bool 是表类型(string 类型)
{
    if (类型 == 表类型)
        return true;
    return 类型.length > "表<".length + 1 &&
        类型[0 .. "表<".length] == "表<" &&
        类型[$ - 1] == '>';
}

/// 生成携带元素类型的表类型。元素类型为空或任意时退化为普通表。
string 带元素表类型(string 元素)
{
    if (元素.length == 0 || 元素 == 任意类型)
        return 表类型;
    return "表<" ~ 元素 ~ ">";
}

/// 读取表元素类型；普通表返回空字符串。
string 表元素类型(string 类型)
{
    if (!是表类型(类型) || 类型 == 表类型)
        return "";
    return 类型["表<".length .. $ - 1];
}

/// 判断源类型能否赋给目标类型。任意类型在静态检查中作为兼容类型。
/// 字节可以赋给整数与数，整数可以赋给数；反向赋值需要显式转换。
bool 可赋值(string 目标, string 源)
{
    if (目标 == 任意类型 || 源 == 任意类型)
        return true;
    if (目标 == 数类型)
        return 源 == 数类型 || 源 == 整数类型 || 源 == 字节类型;
    if (目标 == 整数类型)
        return 源 == 整数类型 || 源 == 字节类型;
    if (目标 == 表类型)
        return 是表类型(源);
    if (是表类型(目标))
    {
        if (!是表类型(源))
            return false;
        auto 目标元素 = 表元素类型(目标);
        auto 源元素 = 表元素类型(源);
        if (目标元素.length == 0 || 源元素.length == 0)
            return true;
        return 可赋值(目标元素, 源元素);
    }
    return 目标 == 源;
}

/// 判断类型是否允许参与数值运算。
bool 是数值类型(string 类型)
{
    return 类型 == 数类型 || 类型 == 整数类型 || 类型 == 字节类型 ||
        类型 == 任意类型;
}

/// 判断类型是否属于整数类。整数与字节都支持按位运算，运算结果提升为整数。
bool 是整数或字节(string 类型)
{
    return 类型 == 整数类型 || 类型 == 字节类型;
}

/// 判断类型是否允许比较大小。
bool 可比较大小(string 类型)
{
    return 类型 == 数类型 || 类型 == 整数类型 || 类型 == 字节类型 ||
        类型 == 文类型 || 类型 == 任意类型;
}

/// 判断类型是否可以作为映射键。数值键在运行时按数值相等比较。
bool 可作映射键(string 类型)
{
    return 类型 == 数类型 || 类型 == 整数类型 || 类型 == 字节类型 ||
        类型 == 文类型 || 类型 == 任意类型;
}
