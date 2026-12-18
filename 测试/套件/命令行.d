module 测试.套件.命令行;

import std.algorithm : all, canFind;
import std.file : copy, exists, mkdirRecurse, read, readText, remove;
import std.json : parseJSON;
import std.path : buildPath;
import std.string : splitLines, strip;

import 公共.版本 : 版本号;
import 前端.语法.语法树JSON : 语法树JSON格式, 语法树JSON版本;
import 测试.支持;
import 测试.格式校验 : ELF检查结果, ELF机器类型, ELF权限, ELF程序头类型,
    PE机器类型, MachO常量, 校验ELF, 校验PE, 校验MachO;

/// 读取一致性快照样本清单，忽略空行。
private string[] 快照样本名()
{
    const 路径 = buildPath(项目根, "测试", "一致性", "样本.txt");
    if (!路径.exists)
        throw new Exception("找不到快照样本清单：" ~ 路径);
    string[] 名称;
    foreach (行; readText(路径).splitLines())
    {
        auto 名 = 行.strip;
        if (名.length > 0)
            名称 ~= 名;
    }
    return 名称;
}

private bool 动态槽均在可写段(const ref ELF检查结果 检查)
{
    if (检查.GLOB_DAT目标地址.length == 0)
        return false;
    foreach (槽; 检查.GLOB_DAT目标地址)
    {
        if ((槽 & 7) != 0)
            return false;
        bool 已找到可写段 = false;
        foreach (段; 检查.程序头表)
        {
            if (段.类型 != ELF程序头类型.PT_LOAD ||
                (段.权限 & ELF权限.可写) == 0 || 段.文件大小 < 8)
                continue;
            if (槽 >= 段.虚拟地址 && 槽 - 段.虚拟地址 <= 段.文件大小 - 8)
            {
                已找到可写段 = true;
                break;
            }
        }
        if (!已找到可写段)
            return false;
    }
    return true;
}

void 测试命令行()
{
    auto 版本输出 = 执行([雅言, "版本"]);
    断言(版本输出.码 == 0 && 版本输出.输出.strip() == "雅言编译器 " ~ 版本号,
        "命令行：版本号应为 " ~ 版本号);

    auto 帮助输出 = 执行([雅言, "帮助"]);
    const 帮助文本 = 帮助输出.输出;
    断言(帮助输出.码 == 0 &&
         ["编译", "构建", "运行", "测试", "清理", "锁定", "新建", "检查", "转译", "语法树"].all!(命令 => 帮助文本.canFind(命令)),
         "命令行：帮助应列出主要命令");
    断言(帮助文本.canFind("--后端 原生|LLVM") && 帮助文本.canFind("--backend") &&
        帮助文本.canFind("尚未接入"),
        "命令行：帮助应说明后端选项、英文别名与 LLVM 未接入状态");

    const 后端源 = 写源("后端选择", `输出“后端选择可用”。` ~ "\n");
    foreach (名; ["native", "原生"])
    {
        const 输出 = buildPath(临时, "后端_" ~ 名 ~ 后缀);
        const 编译 = 执行([雅言, "编译", 后端源, "-o", 输出, "--后端", 名]);
        const 运行 = 输出.exists ? 运行程序(输出) : 结果.init;
        断言(编译.码 == 0 && 运行.码 == 0 && 文本(运行) == "后端选择可用",
            "命令行：--后端 " ~ 名 ~ " 应使用原生后端编译并运行");
        if (输出.exists)
            remove(输出);
    }
    foreach (名; ["LLVM", "llvm"])
    {
        const 输出 = buildPath(临时, "后端LLVM_" ~ 名 ~ 后缀);
        const 编译 = 执行([雅言, "编译", 后端源, "-o", 输出, "--后端", 名]);
        断言(编译.码 != 0 && !输出.exists &&
            编译.输出.canFind("LLVM") && 编译.输出.canFind("尚未接入") &&
            编译.输出.canFind("可用后端") && 编译.输出.canFind("原生"),
            "命令行：--后端 " ~ 名 ~ " 应明确报告 LLVM 尚未接入且不生成输出");
        if (输出.exists)
            remove(输出);
    }
    {
        const 输出 = buildPath(临时, "后端英文别名" ~ 后缀);
        const 编译 = 执行([雅言, "编译", 后端源, "-o", 输出, "--backend", "native"]);
        const 运行 = 输出.exists ? 运行程序(输出) : 结果.init;
        断言(编译.码 == 0 && 运行.码 == 0 && 文本(运行) == "后端选择可用",
            "命令行：--backend 英文写法应选择原生后端");
        if (输出.exists)
            remove(输出);
    }
    {
        const 输出 = buildPath(临时, "后端非法" ~ 后缀);
        const 编译 = 执行([雅言, "编译", 后端源, "-o", 输出, "--后端", "火星"]);
        断言(编译.码 != 0 && !输出.exists &&
            编译.输出.canFind("未知的编译后端") && 编译.输出.canFind("可用后端"),
            "命令行：未知后端名称应明确报错且不生成输出");
        if (输出.exists)
            remove(输出);
    }
    {
        const 输出 = buildPath(临时, "后端组合.elf");
        const 编译 = 执行([雅言, "编译", 后端源, "-o", 输出, "--后端", "原生",
            "--目标", "linux-x86_64", "--发布"]);
        const(ubyte)[] 字节;
        if (输出.exists)
            字节 = cast(const(ubyte)[]) read(输出);
        断言(编译.码 == 0 && 输出.exists && 校验ELF(字节).通过(),
            "命令行：--后端 应与目标与发布模式组合使用");
        if (输出.exists)
            remove(输出);
    }
    {
        const 转译输出 = buildPath(临时, "后端转译拒绝.ir");
        const 转译 = 执行([雅言, "转译", 后端源, "-o", 转译输出, "--后端", "原生"]);
        const 检查 = 执行([雅言, "检查", 后端源, "--后端", "原生"]);
        const 语法树 = 执行([雅言, "语法树", 后端源, "--后端", "原生"]);
        断言(转译.码 != 0 && 转译.输出.canFind("只用于编译") && !转译输出.exists &&
            检查.码 != 0 && 检查.输出.canFind("只用于编译") &&
            语法树.码 != 0 && 语法树.输出.canFind("只用于编译"),
            "命令行：无后端意义的命令应拒绝 --后端");
        if (转译输出.exists)
            remove(转译输出);
    }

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

    写源("诊断坏模块",
        `本模块公开坏。` ~ "\n" ~
        `坏函数如下：` ~ "\n" ~
        `    甲（数值）为“文”。` ~ "\n");
    const 导入错误源 = 写源("诊断导入", `引《诊断坏模块》。` ~ "\n" ~ `输出坏。` ~ "\n");
    auto 导入错误 = 执行([雅言, "检查", 导入错误源]);
    auto 导入错误JSON = 执行([雅言, "检查", 导入错误源, "--json"]);
    try
    {
        auto 对象 = parseJSON(导入错误JSON.输出);
        auto 诊断 = 对象["diagnostics"][0];
         断言(导入错误JSON.码 != 0 && 诊断["code"].get!string == "Y3001" &&
             对象["file"].get!string.canFind("诊断坏模块.雅") &&
             诊断["line"].get!int == 3,
             "命令行：导入模块的错误应归到模块文件");
        断言(导入错误.码 != 0 && 导入错误.输出.canFind("诊断坏模块.雅") &&
             导入错误.输出.canFind("第 3 行"),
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

    auto 样本 = 快照样本名();
    断言(样本.length > 0, "一致性：快照样本清单应至少包含一个样本");
    foreach (名; 样本)
    {
        const 源 = buildPath(项目根, "示例", 名 ~ ".雅");
        const 快照 = buildPath(项目根, "测试", "一致性", "快照", 名 ~ ".json");
        if (!快照.exists)
        {
            断言(false,
                "一致性：快照“" ~ 名 ~ "”缺失；请确认对应示例存在后运行“dub run --config=更新快照”生成");
            continue;
        }
        const 实际 = 执行([雅言, "语法树", 源]);
        const 期望 = readText(快照);
        const 实际文本 = 实际.输出.strip;
        const 期望文本 = 期望.strip;
        断言(实际.码 == 0 && 实际文本 == 期望文本,
            "一致性：" ~ 名 ~ " 的 AST 应与快照一致；如语法有意演进，请运行“dub run --config=更新快照”更新并审查差异");
        const 格式片段 = `"格式":"` ~ 语法树JSON格式 ~ `"`;
        const 版本片段 = `"版本":"` ~ 语法树JSON版本 ~ `"`;
        断言(实际.码 == 0 && 实际文本.canFind(格式片段) && 实际文本.canFind(版本片段) &&
            实际文本.canFind(`"根":`) && 语法树JSON版本 == 版本号,
            "一致性：" ~ 名 ~ " 的语法树输出应为带“格式”、“版本”与“根”的文档信封；请运行“dub run --config=更新快照”更新快照");
    }

    const 默认源 = 写源("默认输出", `输出“默认”。` ~ "\n");
    const 默认程序 = buildPath(临时, "默认输出" ~ 后缀);
    const 默认编译 = 执行([雅言, "编译", 默认源]);
    断言(默认编译.码 == 0 && 默认程序.exists, "命令行：默认输出应使用平台后缀");
    const 默认运行 = 运行程序(默认程序);
    断言(默认运行.码 == 0 && 无换行(默认运行.输出) == "默认", "命令行：默认输出程序应可运行");

    const 转译源 = 写源("转译", `输出“译”。` ~ "\n");
    const 转译文件 = buildPath(临时, "转译.ir");
    const 转译日志 = 执行([雅言, "转译", 转译源, "-o", 转译文件]);
    const 转译文本 = 转译文件.exists ? readText(转译文件) : "";
    断言(转译日志.码 == 0 && 转译文件.exists &&
         转译文本.canFind("模块 程序") && 转译文本.canFind("状态=未链接") &&
         转译文本.canFind("函数 __入口") && 转译文本.canFind("指令表") &&
         转译文本.canFind("未链接键=运行库·输出值") &&
         !转译文本.canFind("函数 运行库·"),
         "命令行：默认转译应输出用户程序未链接中间表示");
    const 默认转译 = 执行([雅言, "转译", 转译源]);
    const 默认转译文件 = buildPath(临时, "转译.ir");
    断言(默认转译.码 == 0 && 默认转译文件.exists &&
         readText(默认转译文件).canFind("模块 程序"),
         "命令行：转译默认输出扩展名应为 .ir");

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

    const 调试转译文件 = buildPath(临时, "调试转译.ir");
    const 调试转译 = 执行([雅言, "转译", 断言源, "-o", 调试转译文件, "--调试"]);
    断言(调试转译.码 == 0 && 调试转译文件.exists &&
        readText(调试转译文件).canFind("函数 __入口"),
        "命令行：调试模式转译应正常输出中间表示");

    const 最终转译文件 = buildPath(临时, "最终转译.ir");
    const 最终转译日志 = 执行([雅言, "转译", 转译源, "-o", 最终转译文件, "--最终"]);
    const 最终转译文本 = 最终转译文件.exists ? readText(最终转译文件) : "";
    断言(最终转译日志.码 == 0 && 最终转译文件.exists &&
        最终转译日志.输出.strip() == "已生成中间表示文件：" ~ 最终转译文件 &&
        最终转译文本.canFind("状态=已链接") &&
        最终转译文本.canFind("要求钩子=真") &&
        最终转译文本.canFind("入口索引=F") &&
        最终转译文本.canFind("初始化=F") &&
        最终转译文本.canFind("函数 运行库·输出值") &&
        最终转译文本.canFind("目标函数=F") &&
        最终转译文本.canFind("根序言=") &&
        !最终转译文本.canFind("未链接键="),
        "命令行：最终转译应输出已链接、优化并校验的完整中间表示");

    const 最终优化源 = 写源("最终优化", `结果（整数）为二加三。` ~ "\n" ~
        `输出结果。` ~ "\n");
    const 最终优化文件 = buildPath(临时, "最终优化.ir");
    const 最终优化日志 = 执行([雅言, "转译", 最终优化源, "-o", 最终优化文件, "--最终"]);
    const 最终优化文本 = 最终优化文件.exists ? readText(最终优化文件) : "";
    断言(最终优化日志.码 == 0 && 最终优化文件.exists &&
        最终优化文本.canFind("状态=已链接") &&
        !最终优化文本.canFind("未链接键=") &&
        !最终优化文本.canFind("(运行库·相加)"),
        "命令行：最终转译应执行快速值运算优化展开");

    const 最终默认源 = 写源("最终默认IR", `输出“终”。` ~ "\n");
    const 最终默认日志 = 执行([雅言, "转译", 最终默认源, "--最终"]);
    const 最终默认文件 = buildPath(临时, "最终默认IR.ir");
    断言(最终默认日志.码 == 0 && 最终默认文件.exists &&
        readText(最终默认文件).canFind("状态=已链接"),
        "命令行：最终转译默认输出扩展名应为 .ir");

    const 英文最终文件 = buildPath(临时, "最终英文.ir");
    const 英文最终日志 = 执行([雅言, "转译", 转译源, "-o", 英文最终文件, "--final"]);
    断言(英文最终日志.码 == 0 && 英文最终文件.exists &&
        readText(英文最终文件).canFind("状态=已链接"),
        "命令行：--final 应与 --最终 等价");

    const 自动目录输出 = buildPath(临时, "最终目录", "子目录", "自动.ir");
    const 自动目录日志 = 执行([雅言, "转译", 转译源, "-o", 自动目录输出, "--最终"]);
    断言(自动目录日志.码 == 0 && 自动目录输出.exists &&
        readText(自动目录输出).canFind("状态=已链接"),
        "命令行：最终转译应创建不存在的输出目录");

    const 调试程序 = buildPath(临时, "调试断言" ~ 后缀);
    const 调试编译 = 执行([雅言, "编译", 断言源, "-o", 调试程序, "--调试"]);
    const 调试运行 = 运行程序(调试程序);
    断言(调试编译.码 == 0 && 调试运行.码 != 0 && 调试运行.输出.canFind("R4001"),
         "命令行：调试构建应保留断言并可编译运行");

    const 发布转译文件 = buildPath(临时, "发布断言转译.ir");
    const 发布转译日志 = 执行([雅言, "转译", 断言源, "-o", 发布转译文件, "--发布"]);
    断言(发布转译日志.码 == 0 && 发布转译文件.exists &&
        !readText(发布转译文件).canFind("运行库·断言"),
        "命令行：发布模式转译应禁用断言原语");

    const 缺失最终源 = buildPath(临时, "不存在最终源.雅");
    const 缺失最终日志 = 执行([雅言, "转译", 缺失最终源, "--最终"]);
    断言(缺失最终日志.码 == 1 && 缺失最终日志.输出.canFind("找不到源文件"),
        "命令行：最终转译缺少源文件应返回错误");

    const 非法最终参数 = 执行([雅言, "编译", 转译源, "--最终"]);
    断言(非法最终参数.码 == 1 && 非法最终参数.输出.canFind("只用于转译"),
        "命令行：非转译命令应拒绝 --最终");

    const 缺输出值日志 = 执行([雅言, "转译", 转译源, "-o"]);
    断言(缺输出值日志.码 == 1 && 缺输出值日志.输出.canFind("之后应写输出文件名"),
        "命令行：转译缺少输出路径值应报告参数错误");

    const 输出目录路径 = buildPath(临时, "最终输出目录");
    mkdirRecurse(输出目录路径);
    const 写失败日志 = 执行([雅言, "转译", 转译源, "-o", 输出目录路径, "--最终"]);
    断言(写失败日志.码 == 1 && 写失败日志.输出.canFind("无法写入中间表示文件"),
        "命令行：最终转译写入目录路径应报告错误");
    const 英文版本 = 执行([雅言, "version"]);
    断言(英文版本.码 == 0 && 英文版本.输出.canFind("雅言编译器"),
         "命令行：version 英文命令应输出编译器版本");

    const 英文检查 = 执行([雅言, "check", 检查错误源, "--language", "chinese"]);
    断言(英文检查.码 == 1 && 英文检查.输出.canFind("类型不匹配"),
         "命令行：check 与 --language 英文写法应可用");
    // 发行布局：可执行文件与标准库及运行库目录相邻时应能解析并编译运行。
    const 布局区 = buildPath(临时, "发行布局");
    mkdirRecurse(buildPath(布局区, "标准库"));
    copy(雅言, buildPath(布局区, "雅言" ~ 后缀));
    copy(buildPath(项目根, "标准库", "数学.雅"), buildPath(布局区, "标准库", "工具.雅"));
    复制目录(buildPath(项目根, "运行库", "雅言"), buildPath(布局区, "运行库", "雅言"));
    复制目录(buildPath(项目根, "运行库", "平台"), buildPath(布局区, "运行库", "平台"));
    写文本(buildPath(布局区, "布局.雅"), `引入《工具》。
输出三的阶乘。
`);
    const 布局编译器 = buildPath(布局区, "雅言" ~ 后缀);
    const 布局程序 = buildPath(布局区, "布局" ~ 后缀);
    const 布局编译 = 执行([布局编译器, "编译", buildPath(布局区, "布局.雅"),
        "-o", 布局程序], 布局区);
    断言(布局编译.码 == 0 && 布局程序.exists,
         "命令行：可执行文件与标准库及运行库相邻时应能编译");
    const 布局运行 = 布局程序.exists ? 运行程序(布局程序) : 结果.init;
    断言(布局运行.码 == 0 && 无换行(布局运行.输出) == "6",
         "命令行：发行布局编译的程序应能解析运行库并运行");
    const 打包构建 = 执行DUB(["dub", "build", "--config=打包"], 项目根);
    断言(打包构建.码 == 0, "命令行：打包配置应能编译：" ~ 打包构建.输出);
    // 交叉目标：平台名解析与原生多格式生成，不依赖 zig 等外部工具链。
    const 交叉源 = 写源("交叉", `输出“甲”。` ~ "\n");
    const 无目标 = 执行([雅言, "编译", 交叉源, "--目标", "plan9-x86"]);
    断言(无目标.码 == 1 && 无目标.输出.canFind("未知的编译目标"),
         "命令行：未知编译目标应报告");

    const(ubyte)[] 生成目标(string 目标, string 文件名, out int 码)
    {
        const 输出 = buildPath(临时, 文件名);
        const 编译 = 执行([雅言, "编译", 交叉源, "--目标", 目标, "-o", 输出]);
        码 = 编译.码;
        const(ubyte)[] 空;
        return 输出.exists ? cast(const(ubyte)[]) read(输出) : 空;
    }

    int Linux码;
    const Linux字节 = 生成目标("linux-x86_64", "交叉Linux", Linux码);
    auto Linux检查 = 校验ELF(Linux字节);
    断言(Linux码 == 0 && Linux检查.通过() &&
         Linux检查.机器类型 == ELF机器类型.x86_64,
         "命令行：linux-x86_64 应生成合法 x86_64 ELF");

    int LinuxArm码;
    const LinuxArm字节 = 生成目标("linux-aarch64", "交叉LinuxArm64", LinuxArm码);
    auto LinuxArm检查 = 校验ELF(LinuxArm字节);
    断言(LinuxArm码 == 0 && LinuxArm检查.通过() &&
         LinuxArm检查.文件类型 == 2 && LinuxArm检查.机器类型 == ELF机器类型.aarch64,
         "命令行：linux-aarch64 应生成合法 ELF64 机器 183");

    int Windows码;
    const Windows字节 = 生成目标("windows-x86_64", "交叉Windows.exe", Windows码);
    auto Windows检查 = 校验PE(Windows字节);
    断言(Windows码 == 0 && Windows检查.通过() &&
         Windows检查.机器类型 == PE机器类型.x86_64,
         "命令行：windows-x86_64 应生成合法 x86_64 PE");

    int WindowsArm码;
    const WindowsArm字节 = 生成目标("windows-aarch64", "交叉WindowsArm64.exe", WindowsArm码);
    auto WindowsArm检查 = 校验PE(WindowsArm字节);
    断言(WindowsArm码 == 0 && WindowsArm检查.通过() &&
         WindowsArm检查.机器类型 == PE机器类型.arm64 &&
         WindowsArm检查.机器类型 == 0xAA64,
         "命令行：windows-aarch64 应生成合法 ARM64 PE");

    int Mac码;
    const Mac字节 = 生成目标("macos-x86_64", "交叉MacX64", Mac码);
    auto Mac检查 = 校验MachO(Mac字节);
    断言(Mac码 == 0 && Mac检查.通过() &&
         Mac检查.CPU类型 == MachO常量.CPU_X86_64,
         "命令行：macos-x86_64 应生成合法 x86_64 Mach-O");

    int MacArm码;
    const MacArm字节 = 生成目标("macos-arm64", "交叉MacArm64", MacArm码);
    auto MacArm检查 = 校验MachO(MacArm字节, true);
    断言(MacArm码 == 0 && MacArm检查.通过() &&
         MacArm检查.CPU类型 == MachO常量.CPU_ARM64 &&
         MacArm检查.存在代码签名 && MacArm检查.签名哈希匹配,
         "命令行：macos-arm64 应生成带有效代码签名的 ARM64 Mach-O");

    int 裸机码;
    const 裸机字节 = 生成目标("裸机", "交叉裸机.elf", 裸机码);
    auto 裸机检查 = 校验ELF(裸机字节);
    断言(裸机码 == 0 && 裸机检查.通过() &&
         裸机检查.文件类型 == 2 && 裸机检查.机器类型 == ELF机器类型.x86_64,
         "命令行：裸机应生成合法 x86_64 ELF64");

    const 外部源 = 写源("外部导入",
        `输出字符由外部提供，接受字符（整数），返回整数，外部名是“putchar”。` ~ "\n" ~
        `结果（整数）为以六十五求输出字符。` ~ "\n" ~
        `输出结果。` ~ "\n");
    const(ubyte)[] 编译外部目标(string 目标, string 文件名, out int 码)
    {
        const 输出 = buildPath(临时, 文件名);
        const 编译 = 执行([雅言, "编译", 外部源, "--目标", 目标, "-o", 输出]);
        码 = 编译.码;
        const(ubyte)[] 空;
        return 输出.exists ? cast(const(ubyte)[]) read(输出) : 空;
    }

    int 动态Linux码;
    const 动态Linux = 编译外部目标("linux-x86_64", "动态导入Linux", 动态Linux码);
    auto 动态Linux检查 = 校验ELF(动态Linux);
    断言(动态Linux码 == 0 && 动态Linux检查.通过() &&
         动态Linux检查.是动态 && 动态Linux检查.存在PT_INTERP &&
         动态Linux检查.存在PT_DYNAMIC &&
         动态Linux检查.动态链接器.canFind("ld-linux-x86-64") &&
         动态Linux检查.动态库.canFind("libc.so.6") &&
         动态Linux检查.动态导入符号.canFind("putchar") &&
         动态槽均在可写段(动态Linux检查) &&
         动态Linux检查.重定位数量 >= 1 && 动态Linux检查.重定位类型 == 6,
         "命令行：linux-x86_64 外部函数应生成动态 ELF 与 GLOB_DAT 重定位");

    int 动态LinuxArm码;
    const 动态LinuxArm = 编译外部目标("linux-aarch64", "动态导入LinuxArm64",
        动态LinuxArm码);
    auto 动态LinuxArm检查 = 校验ELF(动态LinuxArm);
    断言(动态LinuxArm码 == 0 && 动态LinuxArm检查.通过() &&
         动态LinuxArm检查.是动态 && 动态LinuxArm检查.存在PT_INTERP &&
         动态LinuxArm检查.存在PT_DYNAMIC &&
         动态LinuxArm检查.动态链接器.canFind("ld-linux-aarch64") &&
         动态LinuxArm检查.动态库.canFind("libc.so.6") &&
         动态LinuxArm检查.动态导入符号.canFind("putchar") &&
         动态槽均在可写段(动态LinuxArm检查) &&
         动态LinuxArm检查.重定位数量 >= 1 && 动态LinuxArm检查.重定位类型 == 1025,
         "命令行：linux-aarch64 外部函数应生成动态 ELF 与 GLOB_DAT 重定位");

    int 动态Windows码;
    const 动态Windows = 编译外部目标("windows-x86_64", "动态导入Windows.exe", 动态Windows码);
    auto 动态Windows检查 = 校验PE(动态Windows);
    bool 动态Windows有Ucrt = false;
    bool 动态Windows有Putchar = false;
    foreach (dll; 动态Windows检查.导入表)
    {
        if (dll.名称 == "ucrtbase.dll")
        {
            动态Windows有Ucrt = true;
            foreach (函数名; dll.函数名)
                if (函数名 == "putchar")
                    动态Windows有Putchar = true;
        }
    }
    断言(动态Windows码 == 0 && 动态Windows检查.通过() &&
         动态Windows检查.机器类型 == PE机器类型.x86_64 &&
         动态Windows有Ucrt && 动态Windows有Putchar,
         "命令行：windows-x86_64 外部函数应默认导入 ucrtbase.dll!putchar");

    int 动态WindowsArm码;
    const 动态WindowsArm = 编译外部目标("windows-aarch64",
        "动态导入WindowsArm64.exe", 动态WindowsArm码);
    auto 动态WindowsArm检查 = 校验PE(动态WindowsArm);
    bool 动态WindowsArm有Ucrt = false;
    bool 动态WindowsArm有Putchar = false;
    foreach (dll; 动态WindowsArm检查.导入表)
    {
        if (dll.名称 == "ucrtbase.dll")
        {
            动态WindowsArm有Ucrt = true;
            foreach (函数名; dll.函数名)
                if (函数名 == "putchar")
                    动态WindowsArm有Putchar = true;
        }
    }
    断言(动态WindowsArm码 == 0 && 动态WindowsArm检查.通过() &&
         动态WindowsArm检查.机器类型 == PE机器类型.arm64 &&
         动态WindowsArm有Ucrt && 动态WindowsArm有Putchar,
         "命令行：windows-aarch64 外部函数应默认导入 ucrtbase.dll!putchar");

    int 动态Mac码;
    const 动态Mac = 编译外部目标("macos-x86_64", "动态导入MacX64", 动态Mac码);
    auto 动态Mac检查 = 校验MachO(动态Mac);
    bool 动态Mac有桩 = false;
    bool 动态Mac有槽 = false;
    foreach (段; 动态Mac检查.段表)
        foreach (节; 段.节表)
        {
            if (节.节名 == "__stubs")
                动态Mac有桩 = true;
            if (节.节名 == "__got")
                动态Mac有槽 = true;
        }
    断言(动态Mac码 == 0 && 动态Mac检查.通过() &&
         动态Mac检查.CPU类型 == MachO常量.CPU_X86_64 &&
         动态Mac有桩 && 动态Mac有槽 &&
         canFind(cast(const(char)[]) 动态Mac, "/usr/lib/libSystem.B.dylib") &&
         canFind(cast(const(char)[]) 动态Mac, "putchar"),
         "命令行：macos-x86_64 外部函数应生成 libSystem 导入 Mach-O");

    int 动态MacArm码;
    const 动态MacArm = 编译外部目标("macos-arm64", "动态导入MacArm64", 动态MacArm码);
    auto 动态MacArm检查 = 校验MachO(动态MacArm, true);
    bool 动态MacArm有桩 = false;
    bool 动态MacArm有槽 = false;
    foreach (段; 动态MacArm检查.段表)
        foreach (节; 段.节表)
        {
            if (节.节名 == "__stubs")
                动态MacArm有桩 = true;
            if (节.节名 == "__got")
                动态MacArm有槽 = true;
        }
    断言(动态MacArm码 == 0 && 动态MacArm检查.通过() &&
         动态MacArm检查.CPU类型 == MachO常量.CPU_ARM64 &&
         动态MacArm检查.存在代码签名 && 动态MacArm检查.签名哈希匹配 &&
         动态MacArm有桩 && 动态MacArm有槽 &&
         canFind(cast(const(char)[]) 动态MacArm, "/usr/lib/libSystem.B.dylib") &&
         canFind(cast(const(char)[]) 动态MacArm, "putchar"),
         "命令行：macos-arm64 外部函数应生成带签名的 libSystem 导入 Mach-O");

    const 交叉构建 = 执行DUB(["dub", "build", "--config=交叉构建"], 项目根);
    断言(交叉构建.码 == 0, "命令行：交叉构建配置应能编译：" ~ 交叉构建.输出);
}
