module 前端.语言.目录;

import std.algorithm.searching : canFind;
import std.array : join;

import 基础.诊断 : 诊断错误;

import 前端.语言.配置 : 语言配置;

import 前端.语言.中文 : 中文配置;
import 前端.语言.英文 : 英文配置;
import 前端.语言.日文 : 日文配置;
import 前端.语言.伪中国语 : 伪中国语配置;

private struct 语言入口
{
    string 标准名;
    string[] 别名;
    语言配置 function() 创建;
}

/// 新增语言时在这里增加一行，配置模块只负责返回语言配置。
private 语言入口[] 语言表 = [
    语言入口("中文", ["汉语", "chinese", "zh"], &中文配置),
    语言入口("英文", ["英语", "english", "en"], &英文配置),
    语言入口("日文", ["日语", "japanese", "ja"], &日文配置),
    语言入口("伪中国语", ["偽中国語", "pseudo-chinese", "pseudo"], &伪中国语配置),
];

/// 按标准名或别名取得语言配置。空名称按中文处理。
语言配置 取语言配置(string 名)
{
    if (名.length == 0)
        return 中文配置();
    foreach (入口; 语言表)
    {
        if (名 == 入口.标准名 || 入口.别名.canFind(名))
            return 入口.创建();
    }
    string[] 可用;
    foreach (入口; 语言表)
        可用 ~= 入口.标准名;
    throw new 诊断错误("未知的源码语言“" ~ 名 ~ "”。可用语言：" ~ 可用.join("、") ~ "。", "Y4001");
}
