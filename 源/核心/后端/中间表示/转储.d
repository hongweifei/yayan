module 后端.中间表示.转储;

import std.array : appender;
import std.conv : to;
import std.format : format;

import 后端.中间表示.基础;
import 后端.中间表示.指令 : 指令, 操作码;
public import 后端.中间表示.指令 : 操作码文本;
import 后端.中间表示.模块;
import 后端.中间表示.标量类型 : 标量类型名称;

private immutable string[] 值标签名称 = [
    "空", "数值", "整数", "字节", "文本", "真伪", "表", "枚举", "长整数", "地址",
    "八位有符号整数", "十六位有符号整数", "十六位无符号整数", "三十二位无符号整数",
    "六十四位无符号整数", "裸指针"
];

private immutable string[] 谓词名称 = [
    "等于", "不等于", "小于", "小于等于", "大于", "大于等于"
];

private immutable string[] 槽位类别名称 = ["字", "值"];

private immutable string[] 函数模式名称 = ["原始", "值"];

string 标签文本(值标签 标签)
{
    const 索引 = cast(size_t) 标签;
    if (索引 >= 值标签名称.length)
        return "未知值标签";
    return 值标签名称[索引];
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
    if (条.目标函数索引 != 无函数)
    {
        if (条.目标函数索引 < 模块.函数表.length)
            行.put(format(" 目标函数=F%d(%s)", 条.目标函数索引,
                模块.函数表[条.目标函数索引].函数键));
        else
            行.put(format(" 目标函数=F%d", 条.目标函数索引));
    }
    if (条.未链接函数键.length > 0)
        行.put(" 未链接键=" ~ 条.未链接函数键);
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
    if (!函数.诊断插桩)
        输出.put(" 诊断=否");
    if (函数.根序言长度 > 0)
        输出.put(format(" 根序言=%d", 函数.根序言长度));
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
            string 目标文本;
            if (线索.目标函数索引 != 无函数)
            {
                if (线索.目标函数索引 < 模块.函数表.length)
                    目标文本 = format("F%d(%s)", 线索.目标函数索引,
                        模块.函数表[线索.目标函数索引].函数键);
                else
                    目标文本 = format("F%d", 线索.目标函数索引);
            }
            else
                目标文本 = "未链接:" ~ 线索.未链接函数键;
            输出.put(format("      指令 %d -> %s%s\n", 线索.指令位置,
                目标文本, 线索.自尾调用 ? " 自尾调用" : ""));
        }
    }
    return 输出.data;
}

string 转储模块(const ref 中间模块 模块)
{
    auto 输出 = appender!string;
    const string 状态文本 = 模块.状态 == 链接状态.已链接 ? "已链接" : "未链接";
    输出.put(format("模块 %s 状态=%s 要求钩子=%s 入口=%s", 模块.名称, 状态文本,
        模块.要求钩子 ? "真" : "假", 模块.入口函数键));
    if (模块.入口函数索引 != 无函数)
        输出.put(format(" 入口索引=F%d", 模块.入口函数索引));
    输出.put("\n");
    void 输出钩子(string 名称, 函数索引 索引)
    {
        if (索引 == 无函数)
            return;
        if (索引 < 模块.函数表.length)
            输出.put(format("    %s=F%d(%s)\n", 名称, 索引,
                模块.函数表[索引].函数键));
        else
            输出.put(format("    %s=F%d\n", 名称, 索引));
    }
    输出钩子("初始化", 模块.运行库钩子.初始化);
    输出钩子("设置参数", 模块.运行库钩子.设置参数);
    输出钩子("关闭", 模块.运行库钩子.关闭);
    输出钩子("进入函数", 模块.运行库钩子.进入函数);
    输出钩子("离开函数", 模块.运行库钩子.离开函数);
    输出钩子("设置位置", 模块.运行库钩子.设置位置);
    输出钩子("根帧进入", 模块.运行库钩子.根帧进入);
    输出钩子("根帧离开", 模块.运行库钩子.根帧离开);
    输出钩子("注册全局", 模块.运行库钩子.注册全局);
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
                参数表.put(标量类型名称(类型));
            }
            输出.put(format("    %d: %s 符号=%s 参数=[%s] 返回=%s%s\n", i,
                声明.函数键, 声明.符号名, 参数表.data,
                标量类型名称(声明.返回类型), 声明.是系统调用 ? " 系统调用" : ""));
        }
    }
    if (模块.全局变量表.length > 0)
    {
        // 全局变量名称是链接与调试使用的完整键，转储原样输出去重后的条目。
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
