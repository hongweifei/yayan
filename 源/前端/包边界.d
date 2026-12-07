module 前端.包边界;

import std.path : absolutePath, buildNormalizedPath, dirSeparator;

import 前端.编译状态 : 包规则;

/// 判断文件属于哪个包。包根目录与包的模块搜索路径都参与归属，
/// 多层目录重叠时取最长前缀；默认包用于项目入口等尚未命中规则的文件。
string 包归属(string 文件, 包规则[string] 规则表, string 默认包 = "")
{
    string 最佳 = 默认包;
    size_t 最佳长度;
    auto 规范文件 = buildNormalizedPath(absolutePath(文件));
    foreach (名, 规则; 规则表)
    {
        foreach (目录; 规则.根目录 ~ 规则.模块路径)
        {
            if (目录.length == 0)
                continue;
            auto 规范目录 = buildNormalizedPath(absolutePath(目录));
            auto 前缀 = 规范目录 ~ dirSeparator;
            bool 位于 = 规范文件 == 规范目录 ||
                (规范文件.length > 前缀.length && 规范文件[0 .. 前缀.length] == 前缀);
            if (!位于)
                continue;
            if (规范目录.length > 最佳长度)
            {
                最佳 = 名;
                最佳长度 = 规范目录.length;
            }
        }
    }
    return 最佳;
}
