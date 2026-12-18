module 测试.工具.更新快照;

import std.file : exists, getcwd, readText, write;
import std.path : buildPath;
import std.process : Config, execute;
import std.stdio : stderr, writeln;
import std.string : splitLines, strip;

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

    const 样本路径 = buildPath(根, "测试", "一致性", "样本.txt");
    if (!样本路径.exists)
        throw new Exception("找不到快照样本清单：" ~ 样本路径);
    string[] 样本名;
    bool[string] 已见;
    foreach (行; readText(样本路径).splitLines())
    {
        auto 名 = 行.strip;
        if (名.length == 0)
            continue;
        if (名 in 已见)
            throw new Exception("快照样本清单存在重复项：" ~ 名);
        已见[名] = true;
        样本名 ~= 名;
    }
    if (样本名.length == 0)
        throw new Exception("快照样本清单为空：" ~ 样本路径);

    foreach (名; 样本名)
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
