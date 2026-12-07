module 驱动.项目清单;

import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.file : exists, getcwd, isDir, isFile, readText;
import std.json : JSONException, JSONType, JSONValue, parseJSON;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, extension, isAbsolute;
import std.string : strip;

import 驱动.平台 : 可执行后缀;
import 前端.语言.目录 : 取语言配置;

/// 项目清单解析后的路径与配置。所有路径均为绝对路径。
struct 项目配置
{
    string 根目录;
    string 清单;
    string 名称;
    string 入口;
    string 输出;
    string 测试入口;
    string 构建目录;
    string 语言 = "中文";
    string[] 模块路径;
    string[string] 依赖;
}

private string 绝对路径(string 根, string 路径)
{
    if (路径.length == 0)
        return 根;
    auto 结果 = isAbsolute(路径) ? 路径 : buildPath(根, 路径);
    return buildNormalizedPath(absolutePath(结果));
}

package void 校验项目名称(string 名称)
{
    if (名称.length == 0 || strip(名称).length == 0)
        throw new Exception("请给出项目名称。");
    if (名称 != strip(名称))
        throw new Exception("项目名称首尾不能有空白。");
    foreach (字符; 名称)
    {
        if (字符 < ' ' || 字符 == '"' || 字符 == '\\' || 字符 == '/' ||
            字符 == ':' || 字符 == '<' || 字符 == '>' || 字符 == '|' ||
            字符 == '?' || 字符 == '*')
            throw new Exception("项目名称不能包含引号、斜杠、冒号、通配符或控制字符。");
    }
    if (名称 == "." || 名称 == "..")
        throw new Exception("项目名称不能是“" ~ 名称 ~ "”。");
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

/// 读取项目清单。入口必须存在；测试入口可以在清单中省略。
项目配置 读项目(string 清单路径)
{
    auto 清单 = buildNormalizedPath(absolutePath(清单路径));
    if (!exists(清单) || !isFile(清单))
        throw new Exception("找不到项目清单：“" ~ 清单 ~ "”。");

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

    auto 根对象 = 取对象(根, "根");
    if (!("项目" in 根对象))
        throw new Exception("项目清单缺少“项目”对象。");

    项目配置 项目;
    项目.清单 = 清单;
    项目.根目录 = buildNormalizedPath(absolutePath(dirName(清单)));
    项目.构建目录 = buildPath(项目.根目录, "构建");

    auto 项对象 = 取对象(根对象["项目"], "项目");
    项目.名称 = 取字符串(项对象, "名称", "", true);
    校验项目名称(项目.名称);
    项目.语言 = 取字符串(项对象, "语言", "中文");
    try
        取语言配置(项目.语言);
    catch (Exception e)
        throw new Exception("项目清单：" ~ e.msg);

    auto 入口相对 = 取字符串(项对象, "入口", "", true);
    项目.入口 = 绝对路径(项目.根目录, 入口相对);
    if (!exists(项目.入口) || !isFile(项目.入口))
        throw new Exception("找不到项目入口：“" ~ 项目.入口 ~ "”。");

    auto 输出相对 = 取字符串(项对象, "输出", "");
    if (输出相对.length == 0)
        项目.输出 = buildPath(项目.根目录, "构建", 项目.名称) ~ 可执行后缀();
    else
    {
        项目.输出 = 绝对路径(项目.根目录, 输出相对);
        if (extension(项目.输出).length == 0)
            项目.输出 ~= 可执行后缀();
    }

    项目.测试入口 = 绝对路径(项目.根目录, "测试/主程序.雅");
    if ("测试" in 根对象)
    {
        auto 测试对象 = 取对象(根对象["测试"], "测试");
        auto 测试相对 = 取字符串(测试对象, "入口", "");
        if (测试相对.length > 0)
            项目.测试入口 = 绝对路径(项目.根目录, 测试相对);
    }

    if ("模块" in 根对象)
    {
        auto 模块对象 = 取对象(根对象["模块"], "模块");
        auto 路径列表 = 取字符串数组(模块对象, "搜索路径");
        if (路径列表.length == 0)
            路径列表 = ["源", "模块"];
        foreach (路径; 路径列表)
            项目.模块路径 ~= 绝对路径(项目.根目录, 路径);
    }
    else
    {
        项目.模块路径 ~= buildPath(项目.根目录, "源");
        项目.模块路径 ~= buildPath(项目.根目录, "模块");
    }

    if ("依赖" in 根对象)
    {
        auto 依赖对象 = 取对象(根对象["依赖"], "依赖");
        foreach (名, 值; 依赖对象)
        {
            if (名.length == 0)
                throw new Exception("项目清单：依赖名不能为空。");
            if (名.canFind("·"))
                throw new Exception("项目清单：依赖名“" ~ 名 ~ "”不能包含“·”。");
            if (名 == 项目.名称)
                throw new Exception("项目清单：依赖名不能与项目名相同。");
            if (值.type != JSONType.string)
                throw new Exception("项目清单：依赖“" ~ 名 ~ "”的路径应为字符串。");
            auto 路径 = 绝对路径(项目.根目录, 值.str);
            if (!exists(路径) || !isDir(路径))
                throw new Exception("找不到依赖“" ~ 名 ~ "”：“" ~ 路径 ~ "”。");
            项目.依赖[名] = 路径;
        }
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

/// 项目模块搜索路径：项目根、清单中的模块路径、本地依赖。
/// 依赖按名称排序，保证未限定模块名的解析顺序稳定。
string[] 项目模块路径(项目配置 项目)
{
    string[] 路径;
    路径 ~= 项目.根目录;
    路径 ~= 项目.模块路径;
    auto 依赖名 = 项目.依赖.keys;
    依赖名.sort;
    foreach (名; 依赖名)
        路径 ~= 项目.依赖[名];
    return 路径;
}

/// 项目自身模块路径：项目根与清单中的模块路径。
string[] 项目自身模块路径(项目配置 项目)
{
    string[] 路径;
    路径 ~= 项目.根目录;
    路径 ~= 项目.模块路径;
    return 路径;
}

/// 包搜索路径：项目名指项目自身，依赖名指依赖目录及其源目录、模块目录。
string[][string] 项目包搜索路径(项目配置 项目)
{
    string[][string] 包路径;
    if (!项目.名称.canFind("·"))
        包路径[项目.名称] = 项目自身模块路径(项目);
    foreach (名, 依赖路径; 项目.依赖)
    {
        包路径[名] ~= 依赖路径;
        包路径[名] ~= buildPath(依赖路径, "源");
        包路径[名] ~= buildPath(依赖路径, "模块");
    }
    return 包路径;
}
