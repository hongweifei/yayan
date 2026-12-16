module 后端.中间表示.转储;

import std.array : appender;
import std.conv : to;
import std.format : format;

import 后端.中间表示.基础;
import 后端.中间表示.指令;
import 后端.中间表示.模块;

private immutable string[] 操作码名称 = [
    "立即数", "复制字", "取槽地址", "取全局地址", "取文本对象",
    "字加", "字减", "字乘", "字除", "字余", "字按位与", "字按位或",
    "字按位异或", "字取反", "字左移", "字右移", "字比较",
    "符号扩展", "零扩展", "截断", "整数转浮点", "浮点转整数",
    "浮点加", "浮点减", "浮点乘", "浮点除", "浮点余", "浮点幂",
    "浮点负", "浮点比较",
    "读内存", "写内存", "端口读", "端口写", "内存屏障", "系统调用",
    "值搬运", "值置文", "值置空", "值置真伪", "值置标签",
    "值取标签", "值取辅助", "值取载荷",
    "调用原始", "调用值", "调用外部",
    "跳转", "条件真跳转", "条件假跳转", "标号", "返回"
];

private immutable string[] 值标签名称 = [
    "空", "数值", "整数", "字节", "文本", "真伪", "表", "枚举", "长整数", "地址"
];

private immutable string[] 谓词名称 = [
    "等于", "不等于", "小于", "小于等于", "大于", "大于等于"
];

private immutable string[] 槽位类别名称 = ["字", "值"];

private immutable string[] 函数模式名称 = ["原始", "值"];

string 操作码文本(操作码 操作)
{
    return 操作码名称[cast(size_t) 操作];
}

string 标签文本(值标签 标签)
{
    return 值标签名称[cast(size_t) 标签];
}

private string 转义文本(const(ubyte)[] 字节)
{
    auto 结果 = appender!string;
    结果.put("\"");
    foreach (字符; 字节)
    {
        switch (字符)
        {
            case '"': 结果.put("\\\""); break;
            case '\\': 结果.put("\\\\"); break;
            case '\n': 结果.put("\\n"); break;
            case '\r': 结果.put("\\r"); break;
            case '\t': 结果.put("\\t"); break;
            default:
                if (字符 >= 32 && 字符 < 127)
                    结果.put(cast(char) 字符);
                else if (字符 >= 128)
                    结果.put(cast(char) 字符);
                else
                    结果.put(format("\\x%02x", 字符));
                break;
        }
    }
    结果.put("\"");
    return 结果.data;
}

private string 位置文本(const ref 指令 条)
{
    if (条.文件.length == 0 && 条.行 <= 0)
        return "";
    return format("  // %s:%d:%d", 条.文件, 条.行, 条.列);
}

private string 转储指令(const ref 中间模块 模块, const ref 指令 条)
{
    auto 行 = appender!string;
    行.put(format("%s", 操作码文本(条.操作)));
    if (条.结果槽位 != 无槽位)
        行.put(format(" 目标=槽%d", 条.结果槽位));
    if (条.源槽位 != 无槽位)
        行.put(format(" 源=槽%d", 条.源槽位));
    if (条.次槽位 != 无槽位)
        行.put(format(" 次=槽%d", 条.次槽位));
    if (条.目标标号 != 无标号)
        行.put(format(" 标号=L%d", 条.目标标号));
    if (条.全局索引 != 无槽位 && 条.全局索引 < 模块.全局变量表.length)
        行.put(format(" 全局=G%d(%s)", 条.全局索引, 模块.全局变量表[条.全局索引].名称));
    if (条.文本索引 != 无槽位 && 条.文本索引 < 模块.文本常量表.length)
        行.put(format(" 文本=T%d(%s)", 条.文本索引,
            转义文本(模块.文本常量表[条.文本索引].字节)));
    if (条.外部索引 != 无槽位 && 条.外部索引 < 模块.外部函数声明表.length)
        行.put(format(" 外部=外%d(%s)", 条.外部索引,
            模块.外部函数声明表[条.外部索引].符号名));
    if (条.函数键.length > 0)
        行.put(" 键=" ~ 条.函数键);
    if (条.参数槽位.length > 0)
    {
        行.put(" 参数=[");
        foreach (i, 槽; 条.参数槽位)
        {
            if (i)
                行.put(", ");
            行.put(format("槽%d", 槽));
        }
        行.put("]");
    }
    switch (条.操作)
    {
        case 操作码.立即数:
        case 操作码.值置真伪:
            行.put(format(" 立即=0x%x", 条.立即字));
            break;
        case 操作码.值置标签:
            行.put(format(" 标签=%s 辅助=%d", 标签文本(条.标签), 条.辅助字));
            if (条.源槽位 == 无槽位)
                行.put(format(" 载荷立即=0x%x", 条.立即字));
            break;
        case 操作码.字比较:
        case 操作码.浮点比较:
            行.put(" 谓词=" ~ 谓词名称[cast(size_t) 条.谓词]);
            break;
        case 操作码.读内存:
        case 操作码.写内存:
        case 操作码.端口读:
        case 操作码.端口写:
            行.put(format(" 宽度=%d", cast(uint) 条.宽度));
            break;
        case 操作码.符号扩展:
        case 操作码.零扩展:
        case 操作码.截断:
            行.put(format(" 宽度=%d", cast(uint) 条.宽度));
            break;
        default:
            break;
    }
    if (条.无符号)
        行.put(" 无符号");
    if (条.是数值 && 条.操作 != 操作码.浮点比较)
        行.put(" 数值");
    行.put(位置文本(条));
    return 行.data;
}

string 转储函数(const ref 中间模块 模块, const ref 中间函数 函数)
{
    auto 输出 = appender!string;
    输出.put(format("  函数 %s [%s] 显示=%s 返回类型=%s",
        函数.函数键, 函数模式名称[cast(size_t) 函数.模式], 函数.显示名, 函数.返回类型));
    if (函数.参数槽位.length > 0)
    {
        输出.put(" 参数槽位=[");
        foreach (i, 槽; 函数.参数槽位)
        {
            if (i)
                输出.put(", ");
            输出.put(format("%d", 槽));
        }
        输出.put("]");
    }
    if (函数.返回槽位 != 无槽位)
        输出.put(format(" 返回槽位=%d", 函数.返回槽位));
    输出.put(format(" 位置=%s:%d:%d\n", 函数.文件, 函数.行, 函数.列));
    输出.put("    槽位表:\n");
    foreach (槽; 函数.槽位表)
    {
        输出.put(format("      %d %s %s 类型=%s%s%s\n", 槽.编号,
            槽位类别名称[cast(size_t) 槽.类别], 槽.名称, 槽.类型,
            槽.是参数 ? " 参数" : "", 槽.是返回 ? " 返回" : ""));
    }
    输出.put("    指令表:\n");
    foreach (i, 条; 函数.指令表)
    {
        输出.put(format("      %d: %s\n", i, 转储指令(模块, 条)));
    }
    if (函数.尾调用线索表.length > 0)
    {
        输出.put("    尾调用线索:\n");
        foreach (线索; 函数.尾调用线索表)
        {
            输出.put(format("      指令 %d -> %s%s\n", 线索.指令位置,
                线索.目标函数键, 线索.自尾调用 ? " 自尾调用" : ""));
        }
    }
    return 输出.data;
}

string 转储模块(const ref 中间模块 模块)
{
    auto 输出 = appender!string;
    输出.put(format("模块 %s 入口=%s\n", 模块.名称, 模块.入口函数键));
    if (模块.外部函数声明表.length > 0)
    {
        输出.put("  外部函数:\n");
        foreach (i, 声明; 模块.外部函数声明表)
        {
            auto 参数表 = appender!string;
            foreach (j, 类型; 声明.参数类型)
            {
                if (j)
                    参数表.put(", ");
                参数表.put(类型);
            }
            输出.put(format("    %d: %s 符号=%s 参数=[%s] 返回=%s%s\n", i,
                声明.函数键, 声明.符号名, 参数表.data,
                声明.返回类型, 声明.是系统调用 ? " 系统调用" : ""));
        }
    }
    if (模块.全局变量表.length > 0)
    {
        输出.put("  全局变量:\n");
        foreach (i, 变量; 模块.全局变量表)
        {
            输出.put(format("    G%d %s 类型=%s 大小=%d%s", i, 变量.名称,
                变量.类型, 变量.大小, 变量.是值变量 ? " 值变量" : " 字变量"));
            if (变量.有初值)
                输出.put(format(" 初值=%s:0x%x", 标签文本(变量.初值标签), 变量.初值字));
            if (变量.初值文本索引 != 无槽位)
                输出.put(format(" 初值文本=T%d", 变量.初值文本索引));
            输出.put("\n");
        }
    }
    if (模块.文本常量表.length > 0)
    {
        输出.put("  文本常量:\n");
        foreach (i, 常量; 模块.文本常量表)
        {
            输出.put(format("    T%d %s\n", i, 转义文本(常量.字节)));
        }
    }
    foreach (函数; 模块.函数表)
        输出.put(转储函数(模块, 函数));
    return 输出.data;
}
