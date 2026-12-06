module 前端.词法.标点;

import std.algorithm.searching : canFind;

/// 雅言源码允许的标点。函数限定名用间隔号“·”连接各段。
immutable string 标点集 = "，。；：、（）“”‘’《》？！·";

bool 是标点(dchar c)
{
    return 标点集.canFind(c);
}
