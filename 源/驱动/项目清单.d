module 驱动.项目清单;

import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.array : join, split;
import std.conv : to;
import std.digest : toHexString;
import std.digest.sha : SHA256;
import std.file : exists, getcwd, isDir, isFile, read, readText;
import std.json : JSONException, JSONType, JSONValue, parseJSON;

/// 清单键的英文写法与中文规范名。两种写法都接受，同一清单里不能重复。
immutable string[string] 清单别名 = [
    "project": "项目",
    "name": "名称",
    "version": "版本",
    "language": "语言",
    "entry": "入口",
    "output": "输出",
    "modules": "模块",
    "paths": "搜索路径",
    "public": "公开",
    "dependencies": "依赖",
    "path": "路径",
    "test": "测试",
    "bare": "裸机",
    "start": "启动",
    "platform": "平台",
    "link": "链接",
    "boot": "引导",
    "c_sources": "C源",
    "asm_sources": "汇编源",
    "heap": "堆",
];

/// 把清单里的英文键改写为中文规范键，递归处理对象与数组。
private void 规范清单键(ref JSONValue 值)
{
    if (值.type == JSONType.array)
    {
        foreach (ref 项; 值.array)
            规范清单键(项);
        return;
    }
    if (值.type != JSONType.object)
        return;
    JSONValue[string] 对象;
    foreach (键, 项; 值.object)
    {
        auto 入口 = 键 in 清单别名;
        string 规范键 = 入口 ? *入口 : 键;
        if (规范键 in 对象)
            throw new Exception("项目清单：键“" ~ 键 ~ "”与“" ~ 规范键 ~ "”重复。");
        JSONValue 复制 = 项;
        规范清单键(复制);
        对象[规范键] = 复制;
    }
    值.object = 对象;
}
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, extension, isAbsolute;
import std.string : strip;

import 驱动.平台 : 可执行后缀;
import 驱动.版本 : 校验版本约束, 版本号, 版本满足, 解析版本号;
import 驱动.项目锁 : 校验锁文件;
import 前端.语言.目录 : 取语言配置;

public import 驱动.项目模型;

/// 项目清单中的原始数据。依赖路径与模块路径仍保持清单里的相对写法。
private struct 清单数据
{
    string 名称;
    string 版本;
    string 语言 = "中文";
    string 入口;
    string 输出;
    string 测试入口;
    string[] 模块路径;
    bool 公开全部 = true;
    string[] 公开模块;
    裸机配置 裸机;
    依赖声明[] 依赖;
}

private void 校验名称(string 名称, string 类别)
{
    if (名称.length == 0 || strip(名称).length == 0)
        throw new Exception("请给出" ~ 类别 ~ "。");
    if (名称 != strip(名称))
        throw new Exception(类别 ~ "首尾不能有空白。");
    foreach (字符; 名称)
    {
        if (字符 < ' ' || 字符 == '"' || 字符 == '\\' || 字符 == '/' ||
            字符 == ':' || 字符 == '<' || 字符 == '>' || 字符 == '|' ||
            字符 == '?' || 字符 == '*')
            throw new Exception(类别 ~ "不能包含引号、斜杠、冒号、通配符或控制字符。");
    }
    if (名称 == "." || 名称 == "..")
        throw new Exception(类别 ~ "不能是“" ~ 名称 ~ "”。");
}

package void 校验项目名称(string 名称)
{
    校验名称(名称, "项目名称");
}

private void 校验依赖名称(string 名称)
{
    校验名称(名称, "依赖名");
    if (名称.canFind("·"))
        throw new Exception("项目清单：依赖名“" ~ 名称 ~ "”不能包含“·”。");
}

private string 绝对路径(string 根, string 路径)
{
    if (路径.length == 0)
        return 根;
    auto 结果 = isAbsolute(路径) ? 路径 : buildPath(根, 路径);
    return buildNormalizedPath(absolutePath(结果));
}

private JSONValue[string] 取对象(JSONValue 值, string 名称)
{
    if (值.type != JSONType.object)
        throw new Exception("项目清单：“" ~ 名称 ~ "”应为对象。");
    return 值.object;
}

private string 取字符串(JSONValue[string] 对象, string 键, string 默认值 = "", bool 必填 = false)
{
    if (!(键 in 对象))
    {
        if (必填)
            throw new Exception("项目清单缺少“" ~ 键 ~ "”。");
        return 默认值;
    }
    auto 值 = 对象[键];
    if (值.type != JSONType.string)
        throw new Exception("项目清单：“" ~ 键 ~ "”应为字符串。");
    return 值.str;
}

private string[] 取字符串数组(JSONValue[string] 对象, string 键)
{
    if (!(键 in 对象))
        return [];
    auto 值 = 对象[键];
    if (值.type != JSONType.array)
        throw new Exception("项目清单：“" ~ 键 ~ "”应为字符串数组。");
    string[] 结果;
    foreach (项; 值.array)
    {
        if (项.type != JSONType.string)
            throw new Exception("项目清单：“" ~ 键 ~ "”的每一项都应为字符串。");
        结果 ~= 项.str;
    }
    return 结果;
}

private string 规范公开模块(string 名)
{
    auto 规范 = 名.strip;
    if (规范.length == 0)
        throw new Exception("项目清单：模块.公开 中的模块名不能为空。");
    auto 段 = 规范.split("·");
    foreach (段名; 段)
    {
        if (段名.length == 0)
            throw new Exception("项目清单：模块.公开 的“" ~ 名 ~ "”中“·”两侧应写名称。");
        if (段名 == "." || 段名 == ".." || 段名.canFind('/') || 段名.canFind('\\'))
            throw new Exception("项目清单：模块.公开 含有非法模块名“" ~ 名 ~ "”。");
    }
    return 段.join("·");
}

private 依赖声明[] 读取依赖声明(JSONValue[string] 根对象)
{
    if (!("依赖" in 根对象))
        return [];
    auto 依赖值 = 根对象["依赖"];
    if (依赖值.type != JSONType.object)
        throw new Exception("项目清单：“依赖”应为对象。");

    依赖声明[] 结果;
    auto 名称列表 = 依赖值.object.keys;
    名称列表.sort;
    foreach (名; 名称列表)
    {
        校验依赖名称(名);
        auto 值 = 依赖值.object[名];
        string 路径;
        string 版本约束 = "*";
        if (值.type == JSONType.string)
            路径 = 值.str;
        else if (值.type == JSONType.object)
        {
            foreach (键, 忽略; 值.object)
            {
                if (键 != "路径" && 键 != "版本")
                    throw new Exception("项目清单：依赖“" ~ 名 ~ "”含有未知字段“" ~ 键 ~ "”。");
            }
            路径 = 取字符串(值.object, "路径", "", true);
            版本约束 = 取字符串(值.object, "版本", "*");
        }
        else
            throw new Exception("项目清单：依赖“" ~ 名 ~ "”的路径应为字符串或对象。");
        if (路径.length == 0)
            throw new Exception("项目清单：依赖“" ~ 名 ~ "”的路径不能为空。");

        string 错误;
        if (!校验版本约束(版本约束, 错误))
            throw new Exception("项目清单：依赖“" ~ 名 ~ "”的" ~ 错误);
        结果 ~= 依赖声明(名, 路径, 版本约束);
    }
    return 结果;
}

private 裸机配置 读取裸机配置(JSONValue[string] 根对象)
{
    if (!("裸机" in 根对象))
        return 裸机配置.init;
    auto 值 = 根对象["裸机"];
    if (值.type != JSONType.object)
        throw new Exception("项目清单：“裸机”应为对象。");
    auto 对象 = 值.object;
    foreach (键, 忽略; 对象)
    {
        if (键 != "启动" && 键 != "平台" && 键 != "链接" && 键 != "引导" &&
            键 != "C源" && 键 != "汇编源" && 键 != "堆")
            throw new Exception("项目清单：裸机配置含有未知字段“" ~ 键 ~ "”。");
    }
    裸机配置 结果;
    结果.启动文件 = 取字符串(对象, "启动");
    结果.平台文件 = 取字符串(对象, "平台");
    结果.链接文件 = 取字符串(对象, "链接");
    结果.引导文件 = 取字符串(对象, "引导");
    结果.C源文件 = 取字符串数组(对象, "C源");
    结果.汇编源文件 = 取字符串数组(对象, "汇编源");
    if ("堆" in 对象)
    {
        auto 堆值 = 对象["堆"];
        if (堆值.type == JSONType.integer)
            结果.堆兆字节 = to!string(堆值.integer);
        else if (堆值.type == JSONType.float_)
            结果.堆兆字节 = to!string(堆值.floating);
        else if (堆值.type == JSONType.string)
            结果.堆兆字节 = 堆值.str;
        else
            throw new Exception("项目清单：裸机的“堆”应为整数、浮点数或字符串。");
    }
    return 结果;
}

/// 读取项目清单的公共部分。需要入口的项目在读完后再检查入口文件。
private 清单数据 读取清单(string 清单, bool 需要入口)
{
    string 文本;
    try
        文本 = readText(清单);
    catch (Exception e)
        throw new Exception("无法读取项目清单“" ~ 清单 ~ "”：" ~ e.msg);
    if (文本.length > 0 && 文本[0] == '\uFEFF')
        文本 = 文本[1 .. $];

    JSONValue 根;
    try
        根 = parseJSON(文本);
    catch (JSONException e)
        throw new Exception("项目清单格式错误：" ~ e.msg);

    规范清单键(根);
    auto 根对象 = 取对象(根, "根");
    if (!("项目" in 根对象))
        throw new Exception("项目清单缺少“项目”对象。");

    清单数据 数据;
    auto 项对象 = 取对象(根对象["项目"], "项目");
    数据.名称 = 取字符串(项对象, "名称", "", true);
    if (需要入口)
        校验项目名称(数据.名称);
    else
        校验名称(数据.名称, "包名称");
    数据.版本 = 取字符串(项对象, "版本", "");
    if (数据.版本.length > 0)
    {
        版本号 版本;
        if (!解析版本号(数据.版本, 版本))
            throw new Exception("项目清单：“版本”应为“主.次.修订”形式。");
    }
    数据.语言 = 取字符串(项对象, "语言", "中文");
    数据.入口 = 取字符串(项对象, "入口", "", 需要入口);
    if (需要入口)
    {
        数据.输出 = 取字符串(项对象, "输出", "");
        if ("测试" in 根对象)
        {
            auto 测试对象 = 取对象(根对象["测试"], "测试");
            数据.测试入口 = 取字符串(测试对象, "入口", "");
        }
    }

    if ("模块" in 根对象)
    {
        auto 模块对象 = 取对象(根对象["模块"], "模块");
        数据.模块路径 = 取字符串数组(模块对象, "搜索路径");
        if (数据.模块路径.length == 0)
            数据.模块路径 = ["源", "模块"];
        if ("公开" in 模块对象)
        {
            数据.公开全部 = false;
            foreach (名; 取字符串数组(模块对象, "公开"))
            {
                auto 规范 = 规范公开模块(名);
                if (数据.公开模块.canFind(规范))
                    throw new Exception("项目清单：模块.公开 中的“" ~ 规范 ~ "”重复。");
                数据.公开模块 ~= 规范;
            }
        }
    }
    else
        数据.模块路径 = ["源", "模块"];

    数据.依赖 = 读取依赖声明(根对象);
    if (需要入口)
        数据.裸机 = 读取裸机配置(根对象);
    return 数据;
}

private string[] 解析路径列表(string 根, string[] 列表)
{
    string[] 结果;
    foreach (路径; 列表)
        结果 ~= 绝对路径(根, 路径);
    return 结果;
}

private void 解析裸机路径(string 根, ref 裸机配置 配置)
{
    if (配置.启动文件.length > 0)
        配置.启动文件 = 绝对路径(根, 配置.启动文件);
    if (配置.平台文件.length > 0)
        配置.平台文件 = 绝对路径(根, 配置.平台文件);
    if (配置.链接文件.length > 0)
        配置.链接文件 = 绝对路径(根, 配置.链接文件);
    if (配置.引导文件.length > 0)
        配置.引导文件 = 绝对路径(根, 配置.引导文件);
    foreach (ref 路径; 配置.C源文件)
        路径 = 绝对路径(根, 路径);
    foreach (ref 路径; 配置.汇编源文件)
        路径 = 绝对路径(根, 路径);
}

private 依赖声明[] 绝对化依赖(string 根, 依赖声明[] 声明)
{
    foreach (ref 项; 声明)
        项.路径 = 绝对路径(根, 项.路径);
    return 声明;
}

private string 清单摘要(string 清单)
{
    try
    {
        auto 内容 = read(清单);
        SHA256 哈希;
        哈希.put(cast(const(ubyte)[]) 内容);
        return toHexString(哈希.finish()).idup;
    }
    catch (Exception e)
        throw new Exception("无法读取依赖清单“" ~ 清单 ~ "”：" ~ e.msg);
}

private bool 是通配约束(string 约束)
{
    auto 规范 = 约束.strip;
    return 规范.length == 0 || 规范 == "*";
}

private string 依赖环文本(string[] 栈, string 包名)
{
    size_t 起点;
    foreach (序号, 名; 栈)
    {
        if (名 == 包名)
        {
            起点 = 序号;
            break;
        }
    }
    string 文本;
    foreach (序号, 名; 栈)
    {
        if (序号 < 起点)
            continue;
        if (文本.length > 0)
            文本 ~= " -> ";
        文本 ~= 名;
    }
    if (文本.length > 0)
        文本 ~= " -> ";
    文本 ~= 包名;
    return 文本;
}

/// 解析一个依赖声明，返回实际包名。已解析的包只校验路径与版本，不重复递归。
private string 解析一个依赖(ref 项目配置 项目, 依赖声明 声明, string[] 栈)
{
    auto 根 = buildNormalizedPath(absolutePath(声明.路径));
    if (!exists(根) || !isDir(根))
        throw new Exception("找不到依赖“" ~ 声明.名称 ~ "”：“" ~ 根 ~ "”。");

    auto 清单 = buildPath(根, "项目.json");
    string 包名 = 声明.名称;
    string 版本;
    string[] 模块路径 = [buildPath(根, "源"), buildPath(根, "模块")];
    依赖声明[] 子依赖;
    string 摘要;
    bool 公开全部 = true;
    string[] 公开模块;
    if (exists(清单) && isFile(清单))
    {
        auto 数据 = 读取清单(清单, false);
        包名 = 数据.名称;
        版本 = 数据.版本;
        模块路径 = 解析路径列表(根, 数据.模块路径);
        子依赖 = 绝对化依赖(根, 数据.依赖);
        摘要 = 清单摘要(清单);
        公开全部 = 数据.公开全部;
        公开模块 = 数据.公开模块;
    }
    else if (!是通配约束(声明.版本约束))
        throw new Exception("依赖“" ~ 声明.名称 ~ "”缺少项目清单，无法校验版本约束“" ~
            声明.版本约束 ~ "”。");

    if (包名 != 声明.名称)
        throw new Exception("依赖“" ~ 声明.名称 ~ "”的清单名称为“" ~ 包名 ~ "”，与依赖名不一致。");
    if (包名 == 项目.名称)
        throw new Exception("依赖“" ~ 包名 ~ "”不能与项目名相同。");
    if (栈.canFind(包名))
        throw new Exception("依赖环：" ~ 依赖环文本(栈, 包名));

    if (版本.length == 0 && !是通配约束(声明.版本约束))
        throw new Exception("依赖“" ~ 包名 ~ "”的项目清单缺少有效版本，无法满足“" ~
            声明.版本约束 ~ "”。");
    if (版本.length > 0)
    {
        string 错误;
        if (!版本满足(声明.版本约束, 版本, 错误))
            throw new Exception("依赖“" ~ 包名 ~ "”的" ~ 错误);
    }

    if (包名 in 项目.依赖表)
    {
        auto 已有 = 项目.依赖表[包名];
        if (已有.根目录 != 根)
            throw new Exception("依赖“" ~ 包名 ~ "”解析到两个目录：\n  " ~
                已有.根目录 ~ "\n  " ~ 根);
        if (已有.版本 != 版本)
            throw new Exception("依赖“" ~ 包名 ~ "”解析到两个版本：“" ~
                已有.版本 ~ "”与“" ~ 版本 ~ "”。");
        return 包名;
    }

    项目.依赖表[包名] = 依赖包(包名, 版本, 根, 清单, 摘要, 模块路径, [],
        公开全部, 公开模块);
    auto 当前 = 项目.依赖表[包名];
    auto 子栈 = 栈 ~ 包名;
    foreach (子; 子依赖)
    {
        auto 子名 = 解析一个依赖(项目, 子, 子栈);
        if (!当前.依赖名.canFind(子名))
            当前.依赖名 ~= 子名;
    }
    项目.依赖表[包名] = 当前;
    return 包名;
}

/// 读取项目清单。入口必须存在；测试入口可以在清单中省略。
/// 默认校验已有锁文件并解析依赖；清理命令可以关闭依赖解析。
项目配置 读项目(string 清单路径, bool 校验锁 = true, bool 解析依赖 = true)
{
    auto 清单 = buildNormalizedPath(absolutePath(清单路径));
    if (!exists(清单) || !isFile(清单))
        throw new Exception("找不到项目清单：“" ~ 清单 ~ "”。");

    auto 数据 = 读取清单(清单, true);
    try
        取语言配置(数据.语言);
    catch (Exception e)
        throw new Exception("项目清单：" ~ e.msg);

    项目配置 项目;
    项目.清单 = 清单;
    项目.根目录 = buildNormalizedPath(absolutePath(dirName(清单)));
    项目.锁文件 = buildPath(项目.根目录, "项目.lock.json");
    项目.构建目录 = buildPath(项目.根目录, "构建");
    项目.名称 = 数据.名称;
    项目.版本 = 数据.版本;
    项目.语言 = 数据.语言;
    项目.裸机 = 数据.裸机;
    解析裸机路径(项目.根目录, 项目.裸机);

    项目.入口 = 绝对路径(项目.根目录, 数据.入口);
    if (!exists(项目.入口) || !isFile(项目.入口))
        throw new Exception("找不到项目入口：“" ~ 项目.入口 ~ "”。");

    if (数据.输出.length == 0)
        项目.输出 = buildPath(项目.根目录, "构建", 项目.名称) ~ 可执行后缀();
    else
    {
        项目.输出 = 绝对路径(项目.根目录, 数据.输出);
        if (extension(项目.输出).length == 0)
            项目.输出 ~= 可执行后缀();
    }

    项目.测试入口 = 绝对路径(项目.根目录, "测试/主程序.雅");
    if (数据.测试入口.length > 0)
        项目.测试入口 = 绝对路径(项目.根目录, 数据.测试入口);

    项目.模块路径 = 解析路径列表(项目.根目录, 数据.模块路径);
    项目.直接依赖 = 绝对化依赖(项目.根目录, 数据.依赖);
    if (解析依赖)
    {
        foreach (声明; 项目.直接依赖)
            解析一个依赖(项目, 声明, []);
    }

    if (解析依赖 && 校验锁 && exists(项目.锁文件))
    {
        string 错误;
        if (!校验锁文件(项目, 错误))
            throw new Exception(错误);
    }
    return 项目;
}

/// 从指定目录向上查找项目清单。
string 找项目清单(string 起目录 = "")
{
    auto 目录 = 起目录.length > 0
        ? buildNormalizedPath(absolutePath(起目录))
        : buildNormalizedPath(absolutePath(getcwd()));
    for (;;)
    {
        auto 候选 = buildPath(目录, "项目.json");
        if (exists(候选) && isFile(候选))
            return 候选;
        auto 父目录 = dirName(目录);
        if (父目录 == 目录)
            break;
        目录 = 父目录;
    }
    throw new Exception("找不到项目清单“项目.json”。请在项目根目录运行，或用“--清单”指定清单路径。");
}

/// 项目自身模块路径：项目根与清单中的模块路径。
string[] 项目自身模块路径(项目配置 项目)
{
    string[] 路径;
    路径 ~= 项目.根目录;
    路径 ~= 项目.模块路径;
    return 路径;
}

/// 包搜索路径：项目名指项目自身，依赖名指依赖根目录及其模块搜索路径。
string[][string] 项目包搜索路径(项目配置 项目)
{
    string[][string] 包路径;
    if (!项目.名称.canFind("·"))
        包路径[项目.名称] = 项目自身模块路径(项目);
    auto 依赖名 = 项目.依赖表.keys;
    依赖名.sort;
    foreach (名; 依赖名)
    {
        包路径[名] ~= 项目.依赖表[名].根目录;
        包路径[名] ~= 项目.依赖表[名].模块路径;
    }
    return 包路径;
}
