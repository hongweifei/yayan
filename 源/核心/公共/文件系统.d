module 公共.文件系统;

import std.algorithm : endsWith, sort;
import std.file : SpanMode, copy, dirEntries, exists, mkdirRecurse;
import std.path : buildPath, dirName;

/// 递归复制目录树，目标目录按源目录结构建立。
void 复制目录树(string 源, string 目标)
{
    mkdirRecurse(目标);
    foreach (条目; dirEntries(源, SpanMode.depth))
    {
        auto 相对 = 条目.name[源.length .. $];
        if (相对.length > 0 && (相对[0] == '/' || 相对[0] == '\\'))
            相对 = 相对[1 .. $];
        auto 目标路径 = buildPath(目标, 相对);
        if (条目.isDir)
            mkdirRecurse(目标路径);
        else
        {
            mkdirRecurse(dirName(目标路径));
            copy(条目.name, 目标路径);
        }
    }
}

/// 收集目录下指定后缀的文件并排序；目录不存在时返回空表。
string[] 收集后缀文件(string 根, string 后缀, bool 递归 = true)
{
    if (!exists(根))
        return [];
    string[] 结果;
    auto 模式 = 递归 ? SpanMode.depth : SpanMode.shallow;
    foreach (条目; dirEntries(根, 模式))
    {
        if (!条目.isDir && 条目.name.endsWith(后缀))
            结果 ~= 条目.name;
    }
    结果.sort;
    return 结果;
}
