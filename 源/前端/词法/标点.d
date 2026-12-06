module 前端.词法.标点;

import std.algorithm.searching : canFind;

/// 雅言源码允许的全角标点。半角标点不属于本语言。
immutable string 标点集 = "，。；：、（）“”‘’《》？！";

bool 是标点(dchar c)
{
    return 标点集.canFind(c);
}
