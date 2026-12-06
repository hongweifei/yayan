module 基础.诊断;

import std.conv : to;

import 基础.JSON : JSON字符串;
import 基础.诊断代码 : 诊断严重性, 严重性名, 默认诊断代码;
import 基础.诊断目录 : 诊断位置, 诊断说明;

/// 编译器按单线程运行；导入模块分析期间保存并恢复该值。
private string 当前诊断语言 = "中文";

/// 设置当前源码语言。诊断位置与已登记的消息按该语言输出。
void 设诊断语言(string 语言)
{
    当前诊断语言 = 语言;
}

/// 读取当前源码语言。
string 诊断语言()
{
    return 当前诊断语言;
}

/// 带位置的编译错误。消息格式与命令行输出保持一致。
class 编译错误 : Exception
{
    int 行;
    int 列;
    string 说明;
    string 本地化说明;
    string 代码;
    诊断严重性 严重性;

    this(int 行, int 列, string 说明, string 代码 = "",
        诊断严重性 严重性 = 诊断严重性.错误)
    {
        auto 实际代码 = 代码.length > 0 ? 代码 : 默认诊断代码(说明);
        auto 本地化 = 诊断说明(说明, 当前诊断语言);
        super(诊断位置(当前诊断语言, 行, 列) ~ 本地化);
        this.行 = 行;
        this.列 = 列;
        this.说明 = 说明;
        this.本地化说明 = 本地化;
        this.代码 = 实际代码;
        this.严重性 = 严重性;
    }
}

/// 在指定位置抛出编译错误。
void 抛错(int 行, int 列, string 说明, string 代码 = "")
{
    throw new 编译错误(行, 列, 说明, 代码);
}

/// 词法错误使用独立代码，供编辑器与 CI 区分扫描阶段。
void 词法错误(int 行, int 列, string 说明)
{
    throw new 编译错误(行, 列, 说明, "Y1001");
}

/// 语法错误使用独立代码，供编辑器与 CI 区分分析阶段。
void 语法错误(int 行, int 列, string 说明)
{
    throw new 编译错误(行, 列, 说明, "Y2001");
}

private string 诊断条目JSON(int 行, int 列, string 代码, 诊断严重性 严重性, string 说明)
{
    return "{\"code\":" ~ JSON字符串(代码) ~
        ",\"severity\":" ~ JSON字符串(严重性名(严重性)) ~
        ",\"line\":" ~ to!string(行) ~
        ",\"column\":" ~ to!string(列) ~
        ",\"message\":" ~ JSON字符串(说明) ~ "}";
}

/// 检查成功时的 JSON 结果。
string 检查成功JSON(string 文件)
{
    return "{\"ok\":true,\"file\":" ~ JSON字符串(文件) ~ ",\"diagnostics\":[]}";
}

/// 没有编译错误、但检查无法开始时的 JSON 结果。
string 检查失败JSON(string 文件, string 说明)
{
    return "{\"ok\":false,\"file\":" ~ JSON字符串(文件) ~
        ",\"diagnostics\":[" ~
        诊断条目JSON(0, 0, "Y5001", 诊断严重性.错误, 说明) ~ "]}";
}

/// 编译错误对应的 JSON 结果，使用当前语言的诊断说明。
string 诊断JSON(编译错误 错误, string 文件)
{
    return "{\"ok\":false,\"file\":" ~ JSON字符串(文件) ~
        ",\"diagnostics\":[" ~
        诊断条目JSON(错误.行, 错误.列, 错误.代码, 错误.严重性, 错误.本地化说明) ~ "]}";
}
