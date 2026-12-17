module 前端.语言.配置;

import std.algorithm.searching : canFind;

/// 源码语言的语法风格。词法配置负责词形，语法风格负责语序与句式。
enum 语法风格
{
    中文,
    英文,
    日文
}

/// 一门自然语言的词法配置与语法风格。语法分析器只读取规范键和规范标点，
/// 具体语言通过关键字、标点、名称字符、连接词和语法风格描述。
struct 语言配置
{
    string 名;
    语法风格 语法 = 语法风格.中文;
    string[string] 关键字;
    string[] 连接词;
    string[dchar] 标点;
    string[string] 符号关键字;
    string[string] 类型别名;
    /// 标准库函数、内置函数与内置常量的本地写法到中文规范名的映射。
    string[string] 标准名别名;
    /// 模块名的本地写法到中文规范名的映射。
    string[string] 模块别名;
    bool 汉字名称;
    bool 假名名称;
    bool 拉丁名称;
    bool 中文数字;
    bool 关键字开头检查 = true;
    /// 为真时圆括号进入词法流，用于函数声明、参数表和调用。
    bool 括号进入词法;
    /// 为真时名称之后的圆括号按调用语法分析。
    bool 括号调用;
    dchar 左双引号 = '“';
    dchar 右双引号 = '”';
    dchar 左单引号 = '‘';
    dchar 右单引号 = '’';
    dchar 左类型括号 = '（';
    dchar 右类型括号 = '）';
    dchar 左书名号 = '《';
    dchar 右书名号 = '》';
    /// 并列成分之间的分隔标点。中文用顿号，逗号只分隔语句；英文与日文用逗号。
    string 并列分隔 = "，";
    /// 为真时取反与否定写在受事之后：甲取反、甲不成立。
    /// 为假时写成前置：~甲、not 甲。负号始终写在数字之前。
    bool 一元后置 = true;
    /// 为真时后缀调用写成“受事 的 函数”，为假时写成“函数 of 受事”。
    bool 后缀受事在前 = true;
    /// 连接受事与函数名的助词。中文写“的”，日文写“の”。
    string 后缀助词 = "的";

    bool 是名称字符(dchar c)
    {
        if (汉字名称 && 是汉字(c))
            return true;
        if (假名名称 && 是假名(c))
            return true;
        if (拉丁名称 && 是拉丁名称字符(c))
            return true;
        return false;
    }

    bool 是连接词(string 词)
    {
        return 连接词.canFind(词);
    }

    /// 把标准库函数、内置函数或内置常量的本地写法解析为中文规范名。
    string 规范标准名(string 名)
    {
        auto p = 名 in 标准名别名;
        return p is null ? 名 : *p;
    }

    /// 把模块路径段的本地写法解析为中文规范名。
    string 规范模块名(string 名)
    {
        auto p = 名 in 模块别名;
        return p is null ? 名 : *p;
    }
}

/// 汉字范围包含扩展 A、基本区与兼容区。
bool 是汉字(dchar c)
{
    return (c >= 0x3400 && c <= 0x4DBF) ||
           (c >= 0x4E00 && c <= 0x9FFF) ||
           (c >= 0xF900 && c <= 0xFAFF) ||
           c == 0x3005;
}

/// 平假名、片假名与片假名长音符号。
bool 是假名(dchar c)
{
    return (c >= 0x3041 && c <= 0x309F) ||
           (c >= 0x30A0 && c <= 0x30FF) ||
           c == 0x30FC;
}

bool 是拉丁字母(dchar c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

bool 是拉丁名称字符(dchar c)
{
    return 是拉丁字母(c) || (c >= '0' && c <= '9') || c == '_';
}

/// 向配置中登记一组同义写法。
void 加关键字(ref 语言配置 配置, string 规范键, string[] 写法)
{
    foreach (词; 写法)
        配置.关键字[词] = 规范键;
}
