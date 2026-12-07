module 驱动.项目锁;

import std.algorithm.sorting : sort;
import std.array : appender;
import std.conv : to;
import std.file : exists, isFile, readText, write;
import std.json : JSONType, JSONValue, parseJSON;
import std.path : relativePath;
import std.string : replace;

import 基础.JSON : JSON字符串;
import 驱动.项目模型;

private struct 锁项
{
    string 名称;
    string 版本;
    string 路径;
    string 清单摘要;
    string[] 依赖;
}

private string 锁路径(项目配置 项目, string 路径)
{
    return relativePath(路径, 项目.根目录).replace("\\", "/");
}

private string[] 排序去重(string[] 值)
{
    auto 结果 = 值.dup;
    结果.sort;
    string[] 去重;
    foreach (项; 结果)
    {
        if (去重.length == 0 || 去重[$ - 1] != 项)
            去重 ~= 项;
    }
    return 去重;
}

/// 按依赖名排序写入项目锁文件。锁文件记录完整依赖图、版本、路径与清单摘要。
void 写入锁文件(项目配置 项目)
{
    auto 依赖名 = 项目.依赖表.keys;
    依赖名.sort;

    auto 缓冲 = appender!string;
    缓冲.put("{\n");
    缓冲.put("  \"格式\": 1,\n");
    缓冲.put("  \"项目\": {\n");
    缓冲.put("    \"名称\": " ~ JSON字符串(项目.名称) ~ ",\n");
    缓冲.put("    \"版本\": " ~ JSON字符串(项目.版本) ~ "\n");
    缓冲.put("  },\n");
    缓冲.put("  \"依赖\": [");
    foreach (序号, 名; 依赖名)
    {
        auto 包 = 项目.依赖表[名];
        缓冲.put(序号 == 0 ? "\n" : ",\n");
        缓冲.put("    {\n");
        缓冲.put("      \"名称\": " ~ JSON字符串(包.名称) ~ ",\n");
        缓冲.put("      \"版本\": " ~ JSON字符串(包.版本) ~ ",\n");
        缓冲.put("      \"路径\": " ~ JSON字符串(锁路径(项目, 包.根目录)) ~ ",\n");
        缓冲.put("      \"清单摘要\": " ~ JSON字符串(包.清单摘要) ~ ",\n");
        缓冲.put("      \"依赖\": [");
        auto 子名 = 排序去重(包.依赖名);
        foreach (子序号, 子; 子名)
        {
            缓冲.put(子序号 == 0 ? "" : ", ");
            缓冲.put(JSON字符串(子));
        }
        缓冲.put("]\n");
        缓冲.put("    }");
    }
    if (依赖名.length > 0)
        缓冲.put("\n");
    缓冲.put("  ]\n");
    缓冲.put("}\n");
    write(项目.锁文件, 缓冲.data);
}

private JSONValue[string] 取对象(JSONValue 值, string 名称)
{
    if (值.type != JSONType.object)
        throw new Exception("“" ~ 名称 ~ "”应为对象。");
    return 值.object;
}

private string 取字符串(JSONValue[string] 对象, string 键, bool 必填 = false)
{
    if (!(键 in 对象))
    {
        if (必填)
            throw new Exception("缺少“" ~ 键 ~ "”。");
        return "";
    }
    auto 值 = 对象[键];
    if (值.type != JSONType.string)
        throw new Exception("“" ~ 键 ~ "”应为字符串。");
    return 值.str;
}

private string[] 取字符串数组(JSONValue[string] 对象, string 键)
{
    if (!(键 in 对象))
        return [];
    auto 值 = 对象[键];
    if (值.type != JSONType.array)
        throw new Exception("“" ~ 键 ~ "”应为字符串数组。");
    string[] 结果;
    foreach (项; 值.array)
    {
        if (项.type != JSONType.string)
            throw new Exception("“" ~ 键 ~ "”的每一项都应为字符串。");
        结果 ~= 项.str;
    }
    return 结果;
}

private 锁项 读取锁项(JSONValue 值)
{
    auto 对象 = 取对象(值, "依赖项");
    auto 名 = 取字符串(对象, "名称", true);
    if (名.length == 0)
        throw new Exception("依赖项名称不能为空。");
    return 锁项(名, 取字符串(对象, "版本"), 取字符串(对象, "路径", true),
        取字符串(对象, "清单摘要"), 排序去重(取字符串数组(对象, "依赖")));
}

private bool 同一依赖集(string[] 甲, string[] 乙)
{
    return 排序去重(甲) == 排序去重(乙);
}

/// 校验锁文件与当前依赖图是否一致。锁文件不存在时由调用方决定是否校验。
bool 校验锁文件(项目配置 项目, out string 错误)
{
    if (!exists(项目.锁文件))
        return true;
    if (!isFile(项目.锁文件))
    {
        错误 = "项目锁文件路径不是文件：“" ~ 项目.锁文件 ~ "”。";
        return false;
    }

    string 文本;
    try
        文本 = readText(项目.锁文件);
    catch (Exception e)
    {
        错误 = "无法读取项目锁文件“" ~ 项目.锁文件 ~ "”：" ~ e.msg;
        return false;
    }

    try
    {
        if (文本.length > 0 && 文本[0] == '\uFEFF')
            文本 = 文本[1 .. $];
        auto 根 = 取对象(parseJSON(文本), "根");
        if (!("格式" in 根) || 根["格式"].type != JSONType.integer)
            throw new Exception("缺少整数“格式”。");
        if (根["格式"].integer != 1)
            throw new Exception("不支持的锁文件格式“" ~ 根["格式"].integer.to!string ~ "”。");

        if (!("项目" in 根))
            throw new Exception("缺少“项目”对象。");
        auto 项目对象 = 取对象(根["项目"], "项目");
        auto 名称 = 取字符串(项目对象, "名称", true);
        auto 版本 = 取字符串(项目对象, "版本");
        if (名称 != 项目.名称)
        {
            错误 = "项目锁文件属于“" ~ 名称 ~ "”，当前项目为“" ~ 项目.名称 ~ "”。" ~
                "\n请运行“雅言 锁定”更新锁文件。";
            return false;
        }
        if (版本 != 项目.版本)
        {
            错误 = "项目版本由“" ~ 版本 ~ "”变为“" ~ 项目.版本 ~ "”。" ~
                "\n请运行“雅言 锁定”更新锁文件。";
            return false;
        }

        if (!("依赖" in 根) || 根["依赖"].type != JSONType.array)
            throw new Exception("“依赖”应为数组。");
        锁项[string] 锁项表;
        foreach (项; 根["依赖"].array)
        {
            auto 锁 = 读取锁项(项);
            if (锁.名称 in 锁项表)
                throw new Exception("依赖“" ~ 锁.名称 ~ "”重复。");
            锁项表[锁.名称] = 锁;
        }

        auto 依赖名 = 项目.依赖表.keys;
        依赖名.sort;
        foreach (名; 依赖名)
        {
            if (!(名 in 锁项表))
            {
                错误 = "项目锁文件缺少依赖“" ~ 名 ~ "”。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
            auto 锁 = 锁项表[名];
            auto 包 = 项目.依赖表[名];
            if (锁.版本 != 包.版本)
            {
                错误 = "依赖“" ~ 名 ~ "”的版本由“" ~ 锁.版本 ~ "”变为“" ~ 包.版本 ~ "”。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
            auto 当前路径 = 锁路径(项目, 包.根目录);
            if (锁.路径 != 当前路径)
            {
                错误 = "依赖“" ~ 名 ~ "”的路径由“" ~ 锁.路径 ~ "”变为“" ~ 当前路径 ~ "”。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
            if (锁.清单摘要 != 包.清单摘要)
            {
                错误 = "依赖“" ~ 名 ~ "”的项目清单已变化。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
            if (!同一依赖集(锁.依赖, 包.依赖名))
            {
                错误 = "依赖“" ~ 名 ~ "”的依赖关系已变化。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
        }
        auto 锁名 = 锁项表.keys;
        锁名.sort;
        foreach (名; 锁名)
        {
            if (!(名 in 项目.依赖表))
            {
                错误 = "项目锁文件含有未解析的依赖“" ~ 名 ~ "”。" ~
                    "\n请运行“雅言 锁定”更新锁文件。";
                return false;
            }
        }
    }
    catch (Exception e)
    {
        错误 = "项目锁文件格式错误：" ~ e.msg;
        return false;
    }
    return true;
}
