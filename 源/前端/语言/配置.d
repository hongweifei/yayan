module 前端.语言.配置;

import std.algorithm.searching : canFind;

/// 一门自然语言的词法配置。语法分析器只读取规范键和规范标点，
/// 具体语言通过关键字、标点、名称字符和连接词描述。
struct 语言配置
{
    string 名;
    string[string] 关键字;
    string[] 连接词;
    string[dchar] 标点;
    string[string] 符号关键字;
    string[string] 类型别名;
    bool 汉字名称;
    bool 假名名称;
    bool 拉丁名称;
    bool 中文数字;
    bool 关键字开头检查 = true;
    dchar 左双引号 = '“';
    dchar 右双引号 = '”';
    dchar 左单引号 = '‘';
    dchar 右单引号 = '’';
    dchar 左类型括号 = '（';
    dchar 右类型括号 = '）';
    dchar 左书名号 = '《';
    dchar 右书名号 = '》';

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
