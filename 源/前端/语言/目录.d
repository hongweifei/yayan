module 前端.语言.目录;

import 前端.语言.配置;

import 前端.语言.中文 : 中文配置;
import 前端.语言.英文 : 英文配置;
import 前端.语言.日文 : 日文配置;
import 前端.语言.伪中国语 : 伪中国语配置;

/// 按名称取得语言配置。空名称按中文处理。
语言配置 取语言配置(string 名)
{
    switch (名)
    {
        case "":
        case "中文":
        case "汉语":
        case "chinese":
        case "zh":
            return 中文配置();
        case "英文":
        case "英语":
        case "english":
        case "en":
            return 英文配置();
        case "日文":
        case "日语":
        case "japanese":
        case "ja":
            return 日文配置();
        case "伪中国语":
        case "偽中国語":
        case "pseudo-chinese":
        case "pseudo":
            return 伪中国语配置();
        default:
            throw new Exception("未知的源码语言“" ~ 名 ~ "”。可用语言：中文、英文、日文、伪中国语。");
    }
}
