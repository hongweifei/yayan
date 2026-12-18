module 驱动.项目.清单读取;

import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.array : join, split;
import std.digest : toHexString;
import std.digest.sha : SHA256;
import std.file : read, readText;
import std.json : JSONException, JSONType, JSONValue, parseJSON;
import std.string : strip;

import 公共.JSON读取 : 取JSON对象, 取JSON字符串, 取JSON字符串数组;
import 驱动.版本 : 校验版本约束, 解析版本号, 版本号;
import 驱动.项目模型 : 依赖声明;
import 后端.接口.编译后端 : 后端标识, 解析后端标识;

/// 清单键的英文写法与中文规范名。两种写法都接受，同一清单里不能重复。
immutable string[string] 清单别名 = [
    "project": "项目",
    "name": "名称",
    "version": "版本",
    "language": "语言",
    "backend": "后端",
    "entry": "入口",
    "output": "输出",
    "modules": "模块",
    "paths": "搜索路径",
    "public": "公开",
    "dependencies": "依赖",
    "path": "路径",
    "test": "测试",
];

/// 项目清单中的原始数据。依赖路径与模块路径仍保持清单里的相对写法。
struct 清单数据
{
    string 名称;
    string 版本;
    string 语言 = "中文";
    后端标识 后端 = 后端标识.原生;
    string 入口;
    string 输出;
    string 测试入口;
    string[] 模块路径;
    bool 公开全部 = true;
    string[] 公开模块;
    依赖声明[] 依赖;
}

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

/// 校验项目名称。
void 校验项目名称(string 名称)
{
    校验名称(名称, "项目名称");
}

private void 校验依赖名称(string 名称)
{
    校验名称(名称, "依赖名");
    if (名称.canFind("·"))
        throw new Exception("项目清单：依赖名“" ~ 名称 ~ "”不能包含“·”。");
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
            路径 = 取JSON字符串(值.object, "路径", "", true, "项目清单：", "项目清单");
            版本约束 = 取JSON字符串(值.object, "版本", "*", false, "项目清单：", "项目清单");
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

/// 读取项目清单的公共部分。需要入口的项目在读完后再检查入口文件。
清单数据 读取清单数据(string 清单, bool 需要入口)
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
    auto 根对象 = 取JSON对象(根, "根", "项目清单：");
    if (!("项目" in 根对象))
        throw new Exception("项目清单缺少“项目”对象。");

    清单数据 数据;
    auto 项对象 = 取JSON对象(根对象["项目"], "项目", "项目清单：");
    数据.名称 = 取JSON字符串(项对象, "名称", "", true, "项目清单：", "项目清单");
    if (需要入口)
        校验项目名称(数据.名称);
    else
        校验名称(数据.名称, "包名称");
    数据.版本 = 取JSON字符串(项对象, "版本", "", false, "项目清单：", "项目清单");
    if (数据.版本.length > 0)
    {
        版本号 版本;
        if (!解析版本号(数据.版本, 版本))
            throw new Exception("项目清单：“版本”应为“主.次.修订”形式。");
    }
    数据.语言 = 取JSON字符串(项对象, "语言", "中文", false, "项目清单：", "项目清单");
    if ("后端" in 项对象)
    {
        auto 后端文本 = 取JSON字符串(项对象, "后端", "", true, "项目清单：", "项目清单");
        try
            数据.后端 = 解析后端标识(后端文本);
        catch (Exception e)
            throw new Exception("项目清单：" ~ e.msg);
    }
    数据.入口 = 取JSON字符串(项对象, "入口", "", 需要入口, "项目清单：", "项目清单");
    if (需要入口)
    {
        数据.输出 = 取JSON字符串(项对象, "输出", "", false, "项目清单：", "项目清单");
        if ("测试" in 根对象)
        {
            auto 测试对象 = 取JSON对象(根对象["测试"], "测试", "项目清单：");
            数据.测试入口 = 取JSON字符串(测试对象, "入口", "", false, "项目清单：", "项目清单");
        }
    }

    if ("模块" in 根对象)
    {
        auto 模块对象 = 取JSON对象(根对象["模块"], "模块", "项目清单：");
        数据.模块路径 = 取JSON字符串数组(模块对象, "搜索路径", "项目清单：");
        if (数据.模块路径.length == 0)
            数据.模块路径 = ["源", "模块"];
        if ("公开" in 模块对象)
        {
            数据.公开全部 = false;
            foreach (名; 取JSON字符串数组(模块对象, "公开", "项目清单："))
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
    return 数据;
}

/// 计算依赖包清单文件的 SHA-256 摘要。
string 清单摘要(string 清单)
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
