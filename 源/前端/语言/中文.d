module 前端.语言.中文;

import 前端.语言.配置;
import 前端.词法.关键字 : 建关键字表;
import 前端.词法.连接词 : 连接词表;
import 前端.词法.标点 : 标点集;
import std.conv : to;

/// 中文配置保持现有文章体关键字、标点与篇章连接词。
语言配置 中文配置()
{
    语言配置 配置;
    配置.名 = "中文";
    配置.汉字名称 = true;
    配置.中文数字 = true;
    配置.关键字 = 建关键字表();
    配置.连接词 = 连接词表.dup;
    foreach (dchar c; 标点集)
        配置.标点[c] = c.to!string;
    return 配置;
}
