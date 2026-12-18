module 公共.诊断;

import std.algorithm : map;
import std.array : join;
import std.conv : to;

import 公共.JSON : JSON字符串;
import 公共.诊断代码 : 诊断严重性, 严重性名;
import 公共.诊断目录 : 诊断位置, 诊断说明;

/// 编译器按单线程运行；导入模块分析期间保存并恢复这些值。
private string 当前诊断语言 = "中文";
private string 当前诊断文件 = "";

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

/// 设置当前正在分析的源文件。诊断对象在构造时记录该路径。
void 设诊断文件(string 文件)
{
    当前诊断文件 = 文件;
}

/// 读取当前正在分析的源文件。
string 诊断文件()
{
    return 当前诊断文件;
}

/// 没有源码位置的配置、项目或命令行诊断。
class 诊断错误 : Exception
{
    string 文件;
    string 代码;

    this(string 说明, string 代码, string 文件 = "")
    {
        super(说明);
        this.文件 = 文件;
        this.代码 = 代码;
    }
}

/// 带位置的编译错误。消息格式与命令行输出保持一致。
class 编译错误 : 诊断错误
{
    int 行;
    int 列;
    string 说明;
    string 本地化说明;
    诊断严重性 严重性;

    this(int 行, int 列, string 说明, string 代码, string 文件 = "")
    {
        auto 本地化 = 诊断说明(说明, 当前诊断语言);
        auto 实际文件 = 文件.length > 0 ? 文件 : 当前诊断文件;
        // 普通文本输出保留诊断代码，便于命令行与集成测试识别；
        // JSON 仍使用不含代码的本地化说明，代码由独立字段给出。
        super(诊断前缀(实际文件, 当前诊断语言, 行, 列) ~ 本地化 ~ " [" ~ 代码 ~ "]",
            代码, 实际文件);
        this.行 = 行;
        this.列 = 列;
        this.说明 = 说明;
        this.本地化说明 = 本地化;
        this.严重性 = 诊断严重性.错误;
    }
}

private string 诊断前缀(string 文件, string 语言, int 行, int 列)
{
    auto 有位置 = 行 > 0 || 列 > 0;
    if (文件.length == 0)
        return 有位置 ? 诊断位置(语言, 行, 列) : "";
    auto 分隔 = 语言 == "英文" ? ": " : "：";
    if (!有位置)
        return 文件 ~ 分隔;
    return 文件 ~ 分隔 ~ 诊断位置(语言, 行, 列);
}

/// 在指定位置抛出编译错误。代码由抛出点明确指定。
void 抛错(int 行, int 列, string 说明, string 代码, string 文件 = "")
{
    auto 旧文件 = 当前诊断文件;
    if (文件.length > 0)
        当前诊断文件 = 文件;
    scope (exit)
        当前诊断文件 = 旧文件;
    throw new 编译错误(行, 列, 说明, 代码);
}

/// 词法错误使用独立代码，供编辑器与 CI 区分扫描阶段。
void 词法错误(int 行, int 列, string 说明)
{
    throw new 编译错误(行, 列, 说明, "Y1001");
}

/// 一次分析中可以恢复的多个诊断。
class 诊断集合 : Exception
{
    诊断错误[] 错误;

    this(诊断错误[] 错误)
    {
        super(错误.length > 0 ? 错误.map!(e => e.msg).join("\n") : "编译失败。");
        this.错误 = 错误;
    }
}

/// 语法错误使用独立代码；名称与模块错误可传入更精确的代码。
void 语法错误(int 行, int 列, string 说明, string 代码 = "Y2001")
{
    throw new 编译错误(行, 列, 说明, 代码);
}

/// 名称与声明诊断可以保留占位节点，不阻止后续类型检查。
bool 是名称诊断(string 代码)
{
    return 代码 == "Y3002";
}

private string 诊断条目JSON(string 文件, int 行, int 列, string 代码,
    诊断严重性 严重性, string 说明)
{
    return "{\"file\":" ~ JSON字符串(文件) ~
        ",\"code\":" ~ JSON字符串(代码) ~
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

/// 没有源码位置的失败结果。代码由调用方按错误类别指定。
string 检查失败JSON(string 文件, string 说明, string 代码 = "Y5001")
{
    return "{\"ok\":false,\"file\":" ~ JSON字符串(文件) ~
        ",\"diagnostics\":[" ~
        诊断条目JSON(文件, 0, 0, 代码, 诊断严重性.错误, 说明) ~ "]}";
}

/// 诊断对象对应的 JSON 条目；文件优先使用错误自身记录的值。
private string 诊断项JSON(诊断错误 错误, string 文件)
{
    int 行;
    int 列;
    auto 消息 = 错误.msg;
    auto 编译 = cast(编译错误) 错误;
    if (编译 !is null)
    {
        行 = 编译.行;
        列 = 编译.列;
        消息 = 编译.本地化说明;
    }
    auto 来源 = 错误.文件.length > 0 ? 错误.文件 : 文件;
    return 诊断条目JSON(来源, 行, 列, 错误.代码, 诊断严重性.错误, 消息);
}

/// 单个诊断对象对应的 JSON 结果。
string 诊断JSON(诊断错误 错误, string 文件)
{
    auto 来源 = 错误.文件.length > 0 ? 错误.文件 : 文件;
    return "{\"ok\":false,\"file\":" ~ JSON字符串(来源) ~
        ",\"diagnostics\":[" ~ 诊断项JSON(错误, 文件) ~ "]}";
}

/// 多个诊断对象对应的 JSON 结果。顶层文件取第一个诊断的来源。
string 诊断列表JSON(诊断错误[] 错误, string 文件)
{
    if (错误.length == 0)
        return 检查成功JSON(文件);
    auto 首个 = 错误[0].文件.length > 0 ? 错误[0].文件 : 文件;
    string[] 条目;
    foreach (e; 错误)
        条目 ~= 诊断项JSON(e, 文件);
    return "{\"ok\":false,\"file\":" ~ JSON字符串(首个) ~
        ",\"diagnostics\":[" ~ 条目.join(",") ~ "]}";
}
