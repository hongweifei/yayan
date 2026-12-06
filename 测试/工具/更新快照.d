module 更新快照;

import std.file : exists, getcwd, write;
import std.path : buildPath;
import std.process : Config, execute;
import std.stdio : stderr, writeln;
import std.string : strip;

version (Windows)
    enum 后缀 = ".exe";
else
    enum 后缀 = "";

void main()
{
    const 根 = getcwd();
    const 雅言 = buildPath(根, "构建", "雅言" ~ 后缀);
    if (!雅言.exists)
    {
        stderr.writeln("找不到编译器：", 雅言);
        throw new Exception("请先运行 dub build --build=release");
    }

    foreach (名; ["语法总览", "英文", "日文", "伪中国语"])
    {
        const 源 = buildPath(根, "示例", 名 ~ ".雅");
        const 快照 = buildPath(根, "测试", "一致性", "快照", 名 ~ ".json");
        const 结果 = execute([雅言, "语法树", 源], null, Config.none, size_t.max, 根);
        if (结果.status != 0)
        {
            stderr.writeln("生成语法树失败：", 名);
            stderr.writeln(结果.output);
            throw new Exception("快照未更新");
        }
        write(快照, 结果.output.strip);
        writeln("已更新 ", 快照);
    }
}
