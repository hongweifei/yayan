module 套件.命令行;

import std.algorithm : all, canFind;
import std.file : copy, exists, mkdirRecurse, read, readText;
import std.json : parseJSON;
import std.path : buildPath;
import std.string : strip;

import 支持;

void 测试命令行()
{
    auto 版本输出 = 执行([雅言, "版本"]);
    断言(版本输出.码 == 0 && 版本输出.输出.strip() == "雅言编译器 0.50", "命令行：版本号应为 0.50");

    auto 帮助输出 = 执行([雅言, "帮助"]);
    const 帮助文本 = 帮助输出.输出;
    断言(帮助输出.码 == 0 &&
         ["编译", "构建", "运行", "测试", "清理", "锁定", "新建", "检查", "转译", "语法树"].all!(命令 => 帮助文本.canFind(命令)),
         "命令行：帮助应列出主要命令");

    auto 检查输出 = 执行([雅言, "检查", buildPath(项目根, "示例", "你好.雅")]);
    断言(检查输出.码 == 0 && 检查输出.输出.canFind("检查通过"), "命令行：检查应完成类型检查");

    auto 检查JSON = 执行([雅言, "检查", buildPath(项目根, "示例", "你好.雅"), "--json"]);
    try
    {
        auto 对象 = parseJSON(检查JSON.输出);
        断言(检查JSON.码 == 0 && 对象["ok"].get!bool && 对象["diagnostics"].array.length == 0,
             "命令行：检查应输出 JSON 成功结果");
    }
    catch (Exception)
    {
        断言(false, "命令行：检查应输出 JSON 成功结果");
    }

    const 检查错误源 = 写源("检查错误", `甲（数值）为“文”。` ~ "\n");
    auto 检查错误 = 执行([雅言, "检查", 检查错误源]);
    断言(检查错误.码 != 0 && 检查错误.输出.canFind("类型不匹配"), "命令行：检查应报告类型错误");

    auto 检查错误JSON = 执行([雅言, "检查", 检查错误源, "--json"]);
    try
    {
        auto 对象 = parseJSON(检查错误JSON.输出);
        auto 诊断 = 对象["diagnostics"][0];
        断言(检查错误JSON.码 != 0 && !对象["ok"].get!bool &&
             诊断["line"].get!int == 1 && 诊断["column"].get!int >= 1 &&
             诊断["message"].get!string.canFind("类型不匹配"),
             "命令行：检查错误应输出 JSON 诊断");
        断言(诊断["code"].get!string == "Y3001" && 诊断["severity"].get!string == "error",
             "命令行：JSON 诊断应带有稳定的类型错误代码与严重级别");
    }
    catch (Exception)
    {
        断言(false, "命令行：检查错误应输出 JSON 诊断");
        断言(false, "命令行：JSON 诊断应带有稳定的类型错误代码与严重级别");
    }

    const 词法错误源 = 写源("诊断代码词法", `甲为@。` ~ "\n");
    auto 词法错误JSON = 执行([雅言, "检查", 词法错误源, "--json"]);
    try
    {
        auto 对象 = parseJSON(词法错误JSON.输出);
        断言(词法错误JSON.码 != 0 && 对象["diagnostics"][0]["code"].get!string == "Y1001",
             "命令行：词法错误应使用 Y1001");
    }
    catch (Exception)
    {
        断言(false, "命令行：词法错误应使用 Y1001");
    }

    const 语法错误源 = 写源("诊断代码语法", `甲为。` ~ "\n");
    auto 语法错误JSON = 执行([雅言, "检查", 语法错误源, "--json"]);
    try
    {
        auto 对象 = parseJSON(语法错误JSON.输出);
        断言(语法错误JSON.码 != 0 && 对象["diagnostics"][0]["code"].get!string == "Y2001",
             "命令行：语法错误应使用 Y2001");
    }
    catch (Exception)
    {
        断言(false, "命令行：语法错误应使用 Y2001");
    }

    const 重复声明源 = 写源("诊断重复声明", `甲（数值）为一。` ~ "\n" ~ `甲（数值）为二。` ~ "\n");
    auto 重复声明JSON = 执行([雅言, "检查", 重复声明源, "--json"]);
    try
    {
        auto 对象 = parseJSON(重复声明JSON.输出);
        断言(重复声明JSON.码 != 0 && 对象["diagnostics"][0]["code"].get!string == "Y3002",
             "命令行：重复声明应使用 Y3002");
    }
    catch (Exception)
    {
        断言(false, "命令行：重复声明应使用 Y3002");
    }

    const 缺失模块源 = 写源("诊断缺失模块", `引《不存在的诊断模块》。` ~ "\n");
    auto 缺失模块JSON = 执行([雅言, "检查", 缺失模块源, "--json"]);
    try
    {
        auto 对象 = parseJSON(缺失模块JSON.输出);
        断言(缺失模块JSON.码 != 0 && 对象["diagnostics"][0]["code"].get!string == "Y4001",
             "命令行：模块错误应使用 Y4001");
    }
    catch (Exception)
    {
        断言(false, "命令行：模块错误应使用 Y4001");
    }

    const 未知语言JSON = 执行([雅言, "检查", 检查错误源, "--语言", "火星文", "--json"]);
    try
    {
        auto 对象 = parseJSON(未知语言JSON.输出);
        断言(未知语言JSON.码 != 0 && 对象["diagnostics"][0]["code"].get!string == "Y4001" &&
             对象["diagnostics"][0]["line"].get!int == 0,
             "命令行：未知语言应使用配置错误代码 Y4001");
    }
    catch (Exception)
    {
        断言(false, "命令行：未知语言应使用配置错误代码 Y4001");
    }

    写源("诊断坏模块", `坏函数如下：` ~ "\n" ~ `    甲（数值）为“文”。` ~ "\n");
    const 导入错误源 = 写源("诊断导入", `引《诊断坏模块》。` ~ "\n" ~ `输出坏。` ~ "\n");
    auto 导入错误 = 执行([雅言, "检查", 导入错误源]);
    auto 导入错误JSON = 执行([雅言, "检查", 导入错误源, "--json"]);
    try
    {
        auto 对象 = parseJSON(导入错误JSON.输出);
        auto 诊断 = 对象["diagnostics"][0];
        断言(导入错误JSON.码 != 0 && 诊断["code"].get!string == "Y3001" &&
             对象["file"].get!string.canFind("诊断坏模块.雅") &&
             诊断["line"].get!int == 2,
             "命令行：导入模块的错误应归到模块文件");
        断言(导入错误.码 != 0 && 导入错误.输出.canFind("诊断坏模块.雅") &&
             导入错误.输出.canFind("第 2 行"),
             "命令行：文本诊断应显示模块文件与行号");
    }
    catch (Exception)
    {
        断言(false, "命令行：导入模块的错误应归到模块文件");
        断言(false, "命令行：文本诊断应显示模块文件与行号");
    }

    const 多类型源 = 写源("多类型诊断", `甲函数如下：
    果一（数值）为“文”。
乙函数如下：
    果二（数值）为“文”。
`);
    const 多类型JSON = 执行([雅言, "检查", 多类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(多类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(多类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：同一文件应收集多个类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：同一文件应收集多个类型诊断");
    }

    const 多语法源 = 写源("多语法诊断", `甲为。
乙为。
`);
    const 多语法JSON = 执行([雅言, "检查", 多语法源, "--json"]);
    try
    {
        auto 对象 = parseJSON(多语法JSON.输出);
        断言(多语法JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：同一文件应恢复并收集多个语法诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：同一文件应恢复并收集多个语法诊断");
    }

    const 函数语法源 = 写源("函数多语法诊断", `甲函数如下：
    乙为；
    丙为。
`);
    const 函数语法JSON = 执行([雅言, "检查", 函数语法源, "--json"]);
    try
    {
        auto 对象 = parseJSON(函数语法JSON.输出);
        断言(函数语法JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：函数体内应恢复并收集多个语法诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：函数体内应恢复并收集多个语法诊断");
    }

    const 函数后续源 = 写源("函数后续诊断", `甲函数如下：
    乙为。
丙。
`);
    const 函数后续JSON = 执行([雅言, "检查", 函数后续源, "--json"]);
    try
    {
        auto 对象 = parseJSON(函数后续JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(函数后续JSON.码 != 0 && 诊断.length == 2 &&
             诊断[1]["line"].get!int == 3,
             "命令行：函数体恢复后应继续分析顶层条目");
    }
    catch (Exception)
    {
        断言(false, "命令行：函数体恢复后应继续分析顶层条目");
    }

    const 函数类型源 = 写源("函数多类型诊断", `甲函数如下：
    输出一减“文”；
    输出二减“文”。
`);
    const 函数类型JSON = 执行([雅言, "检查", 函数类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(函数类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(函数类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：函数体内应逐条收集类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：函数体内应逐条收集类型诊断");
    }

    const 重名类型源 = 写源("重名后类型诊断", `甲函数如下：
    返回一。
甲函数如下：
    返回二。
输出一减“文”。
`);
    const 重名类型JSON = 执行([雅言, "检查", 重名类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(重名类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(重名类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3002" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：重名诊断后应继续收集类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：重名诊断后应继续收集类型诊断");
    }

    const 参数类型源 = 写源("参数多类型诊断", `甲函数接受参数甲（错），返回参数甲。
乙函数接受参数乙（错），返回参数乙。
`);
    const 参数类型JSON = 执行([雅言, "检查", 参数类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(参数类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(参数类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：多个函数的参数类型错误应逐项收集");
    }
    catch (Exception)
    {
        断言(false, "命令行：多个函数的参数类型错误应逐项收集");
    }

    const 语句类型源 = 写源("语句多类型诊断", `输出一减“文”、二减“文”。` ~ "\n");
    const 语句类型JSON = 执行([雅言, "检查", 语句类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(语句类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(语句类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：同一语句应收集多个类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：同一语句应收集多个类型诊断");
    }

    const 内置类型源 = 写源("内置多类型诊断", `输出以一减“文”、二减“文”、三减“文”求置映射。` ~ "\n");
    const 内置类型JSON = 执行([雅言, "检查", 内置类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(内置类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(内置类型JSON.码 != 0 && 诊断.length == 3 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001" &&
             诊断[2]["code"].get!string == "Y3001",
             "命令行：内置调用应逐项收集类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：内置调用应逐项收集类型诊断");
    }

    const 记录类型源 = 写源("记录字段多类型诊断", `点由横（错）、纵（错）组成。` ~ "\n");
    const 记录类型JSON = 执行([雅言, "检查", 记录类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(记录类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(记录类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：记录字段类型错误应逐项收集");
    }
    catch (Exception)
    {
        断言(false, "命令行：记录字段类型错误应逐项收集");
    }

    const 映射类型源 = 写源("映射类型多诊断", `甲将错映射到错。` ~ "\n");
    const 映射类型JSON = 执行([雅言, "检查", 映射类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(映射类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(映射类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：映射键值类型错误应逐项收集");
    }
    catch (Exception)
    {
        断言(false, "命令行：映射键值类型错误应逐项收集");
    }

    const 名称源 = 写源("名称多诊断", `输出乙、丙。
输出一减“文”。
`);
    const 名称JSON = 执行([雅言, "检查", 名称源, "--json"]);
    try
    {
        auto 对象 = parseJSON(名称JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(名称JSON.码 != 0 && 诊断.length == 3 &&
             诊断[0]["code"].get!string == "Y3002" &&
             诊断[1]["code"].get!string == "Y3002" &&
             诊断[2]["code"].get!string == "Y3001",
             "命令行：名称诊断应继续收集后续类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：名称诊断应继续收集后续类型诊断");
    }

    const 函数名源 = 写源("函数名多诊断", `输出以零求未知一、以零求未知二。` ~ "\n");
    const 函数名JSON = 执行([雅言, "检查", 函数名源, "--json"]);
    try
    {
        auto 对象 = parseJSON(函数名JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(函数名JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3002" &&
             诊断[1]["code"].get!string == "Y3002",
             "命令行：同一语句应收集多个函数名诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：同一语句应收集多个函数名诊断");
    }

    const 缩进语法源 = 写源("缩进顶层多语法", `    甲为。
    乙为。
`);
    const 缩进语法JSON = 执行([雅言, "检查", 缩进语法源, "--json"]);
    try
    {
        auto 对象 = parseJSON(缩进语法JSON.输出);
        断言(缩进语法JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：缩进顶层条目应逐条恢复");
    }
    catch (Exception)
    {
        断言(false, "命令行：缩进顶层条目应逐条恢复");
    }

    const 同行语法源 = 写源("同行顶层多语法", `甲为。乙为。` ~ "\n");
    const 同行语法JSON = 执行([雅言, "检查", 同行语法源, "--json"]);
    try
    {
        auto 对象 = parseJSON(同行语法JSON.输出);
        断言(同行语法JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：同一行的顶层条目应逐条恢复");
    }
    catch (Exception)
    {
        断言(false, "命令行：同一行的顶层条目应逐条恢复");
    }

    const 缩进定义源 = 写源("缩进顶层定义恢复", `    丁为。
    甲函数如下：
        输出“甲”。
    丙为。
`);
    const 缩进定义JSON = 执行([雅言, "检查", 缩进定义源, "--json"]);
    try
    {
        auto 对象 = parseJSON(缩进定义JSON.输出);
        断言(缩进定义JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：顶层恢复应识别缩进的函数定义并继续");
    }
    catch (Exception)
    {
        断言(false, "命令行：顶层恢复应识别缩进的函数定义并继续");
    }

    const 嵌套语法源 = 写源("嵌套多语法诊断", `如果真：
    甲为；
    乙为。
`);
    const 嵌套语法JSON = 执行([雅言, "检查", 嵌套语法源, "--json"]);
    try
    {
        auto 对象 = parseJSON(嵌套语法JSON.输出);
        断言(嵌套语法JSON.码 != 0 && 对象["diagnostics"].array.length == 2,
             "命令行：嵌套语句组应逐条恢复并收集语法诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：嵌套语句组应逐条恢复并收集语法诊断");
    }

    const 嵌套类型源 = 写源("嵌套多类型诊断", `如果真：
    输出一减“文”；
    输出二减“文”。
`);
    const 嵌套类型JSON = 执行([雅言, "检查", 嵌套类型源, "--json"]);
    try
    {
        auto 对象 = parseJSON(嵌套类型JSON.输出);
        auto 诊断 = 对象["diagnostics"].array;
        断言(嵌套类型JSON.码 != 0 && 诊断.length == 2 &&
             诊断[0]["code"].get!string == "Y3001" &&
             诊断[1]["code"].get!string == "Y3001",
             "命令行：嵌套语句组应逐条收集类型诊断");
    }
    catch (Exception)
    {
        断言(false, "命令行：嵌套语句组应逐条收集类型诊断");
    }

    foreach (名; ["语法总览", "英文", "日文"])
    {
        const 源 = buildPath(项目根, "示例", 名 ~ ".雅");
        const 快照 = buildPath(项目根, "测试", "一致性", "快照", 名 ~ ".json");
        const 实际 = 执行([雅言, "语法树", 源]);
        const 期望 = readText(快照);
        断言(实际.码 == 0 && 实际.输出.strip == 期望.strip, "一致性：" ~ 名 ~ " 的 AST 应与快照一致");
    }

    const 默认源 = 写源("默认输出", `输出“默认”。` ~ "\n");
    const 默认程序 = buildPath(临时, "默认输出" ~ 后缀);
    const 默认编译 = 执行([雅言, "编译", 默认源]);
    断言(默认编译.码 == 0 && 默认程序.exists, "命令行：默认输出应使用平台后缀");
    const 默认运行 = 运行程序(默认程序);
    断言(默认运行.码 == 0 && 无换行(默认运行.输出) == "默认", "命令行：默认输出程序应可运行");

    const 转译源 = 写源("转译", `输出“译”。` ~ "\n");
    const 转译文件 = buildPath(临时, "转译.c");
    const 转译日志 = 执行([雅言, "转译", 转译源, "-o", 转译文件]);
    断言(转译日志.码 == 0 && 转译文件.exists && readText(转译文件).canFind("int main"),
         "命令行：转译应生成包含主函数的 C 源码");

    const 断言源 = 写源("断言构建", `以一等于二求断言。` ~ "\n");
    const 标准程序 = buildPath(临时, "标准断言" ~ 后缀);
    const 标准编译 = 执行([雅言, "编译", 断言源, "-o", 标准程序]);
    const 标准运行 = 运行程序(标准程序);
    断言(标准编译.码 == 0 && 标准运行.码 != 0 && 标准运行.输出.canFind("R4001"),
         "命令行：标准构建应保留断言并报告 R4001");

    const 发布程序 = buildPath(临时, "发布断言" ~ 后缀);
    const 发布编译 = 执行([雅言, "编译", 断言源, "-o", 发布程序, "--发布"]);
    const 发布运行 = 运行程序(发布程序);
    断言(发布编译.码 == 0 && 发布运行.码 == 0,
         "命令行：发布构建应关闭断言");

    const 调试C = buildPath(临时, "调试行映射.c");
    const 调试转译 = 执行([雅言, "转译", 断言源, "-o", 调试C, "--调试"]);
    断言(调试转译.码 == 0 && 调试C.exists && readText(调试C).canFind("#line "),
         "命令行：调试转译应生成行映射");

    const 标准C = buildPath(临时, "标准行映射.c");
    const 标准转译 = 执行([雅言, "转译", 断言源, "-o", 标准C]);
    断言(标准转译.码 == 0 && 标准C.exists && !readText(标准C).canFind("#line "),
         "命令行：标准转译不应生成行映射");

    const 调试程序 = buildPath(临时, "调试断言" ~ 后缀);
    const 调试编译 = 执行([雅言, "编译", 断言源, "-o", 调试程序, "--调试"]);
    const 调试运行 = 运行程序(调试程序);
    断言(调试编译.码 == 0 && 调试运行.码 != 0 && 调试运行.输出.canFind("R4001"),
         "命令行：调试构建应保留断言并可编译运行");
    const 英文版本 = 执行([雅言, "version"]);
    断言(英文版本.码 == 0 && 英文版本.输出.canFind("雅言编译器"),
         "命令行：version 英文命令应输出编译器版本");

    const 英文检查 = 执行([雅言, "check", 检查错误源, "--language", "chinese"]);
    断言(英文检查.码 == 1 && 英文检查.输出.canFind("类型不匹配"),
         "命令行：check 与 --language 英文写法应可用");
    // 发行布局：可执行文件与标准库目录相邻时应能解析标准库。
    const 布局区 = buildPath(临时, "发行布局");
    mkdirRecurse(buildPath(布局区, "标准库"));
    copy(雅言, buildPath(布局区, "雅言" ~ 后缀));
    copy(buildPath(项目根, "标准库", "数学.雅"), buildPath(布局区, "标准库", "工具.雅"));
    写文本(buildPath(布局区, "布局.雅"), `引入《工具》。
输出求三的阶乘。
`);
    const 布局检查 = 执行([buildPath(布局区, "雅言" ~ 后缀), "检查", buildPath(布局区, "布局.雅")]);
    断言(布局检查.码 == 0, "命令行：可执行文件与标准库相邻时应能解析标准库");
    const 打包构建 = 执行DUB(["dub", "build", "--config=打包"], 项目根);
    断言(打包构建.码 == 0, "命令行：打包配置应能编译：" ~ 打包构建.输出);
    // 交叉目标：平台名解析与 zig 交叉编译。
    const 交叉源 = 写源("交叉", `输出“甲”。` ~ "\n");
    const 无目标 = 执行([雅言, "编译", 交叉源, "--目标", "plan9-x86"]);
    断言(无目标.码 == 1 && 无目标.输出.canFind("未知的编译目标"),
         "命令行：未知编译目标应报告");

    const 交叉输出 = 临时 ~ "交叉版";
    auto zig = 执行(["zig", "version"]);
    if (zig.码 == 0)
    {
        const 交叉编译 = 执行([雅言, "编译", 交叉源, "--目标", "linux-x86_64", "-o", 交叉输出]);
        断言(交叉编译.码 == 0 && 交叉输出.exists, "命令行：交叉目标应生成可执行文件");
        if (交叉输出.exists)
        {
            const 字节 = cast(const(ubyte)[]) read(交叉输出);
            断言(字节.length > 4 && 字节[0] == 0x7F && 字节[1] == 'E' && 字节[2] == 'L' && 字节[3] == 'F',
                 "命令行：交叉目标应生成目标平台格式");
        }
    }
    else
    {
        const 缺Zig = 执行([雅言, "编译", 交叉源, "--目标", "linux-x86_64", "-o", 交叉输出]);
        断言(缺Zig.码 == 1 && 缺Zig.输出.canFind("zig"),
             "命令行：缺少 zig 时交叉编译应报告");
    }
    const 交叉构建 = 执行DUB(["dub", "build", "--config=交叉构建"], 项目根);
    断言(交叉构建.码 == 0, "命令行：交叉构建配置应能编译：" ~ 交叉构建.输出);
}
