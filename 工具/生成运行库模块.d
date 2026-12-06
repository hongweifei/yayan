module 工具.生成运行库模块;

import std.array : appender;
import std.file : readText, write;
import std.stdio : stderr;
import std.string : replace, splitLines;

/// 把 C 运行库嵌入为 D 模块。参数依次为 C 源文件与目标 D 模块。
int main(string[] 参数)
{
    if (参数.length != 3)
    {
        stderr.writeln("用法：生成运行库模块 C源文件 目标D模块");
        return 1;
    }

    string 文本;
    try
        文本 = readText(参数[1]);
    catch (Exception e)
    {
        stderr.writeln("无法读取运行库“" ~ 参数[1] ~ "”：" ~ e.msg);
        return 1;
    }

    auto 结果 = appender!string;
    结果.put("module 后端.C.运行库;\n\n");
    结果.put("/// 由构建脚本从“运行库/雅言运行库.c”生成，请勿手工修改。\n");
    结果.put("enum 运行库源 = ");
    bool 首 = true;
    foreach (行; 文本.splitLines)
    {
        auto 转义 = 行.replace(`\`, `\\`).replace(`"`, `\"`);
        if (!首)
            结果.put(" ~");
        结果.put(`"`);
        结果.put(转义);
        结果.put(`\n"`);
        首 = false;
    }
    结果.put(";");

    try
        write(参数[2], 结果.data);
    catch (Exception e)
    {
        stderr.writeln("无法写入模块“" ~ 参数[2] ~ "”：" ~ e.msg);
        return 1;
    }
    return 0;
}
