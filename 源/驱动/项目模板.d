module 驱动.项目模板;

import std.file : SpanMode, dirEntries, exists, isDir, mkdirRecurse, write;
import std.path : buildPath;

import 驱动.项目清单 : 校验项目名称;

private string 转义JSON(string 文本)
{
    string 结果;
    foreach (字符; 文本)
    {
        switch (字符)
        {
            case '"': 结果 ~= "\\\""; break;
            case '\\': 结果 ~= "\\\\"; break;
            default: 结果 ~= 字符; break;
        }
    }
    return 结果;
}

/// 在指定目录下创建项目骨架，返回项目根目录。
string 新建项目(string 父目录, string 名称)
{
    校验项目名称(名称);

    auto 根目录 = buildPath(父目录, 名称);
    if (exists(根目录))
    {
        if (!isDir(根目录))
            throw new Exception("目标路径已存在且不是目录：“" ~ 根目录 ~ "”。");
        foreach (项; dirEntries(根目录, SpanMode.shallow))
            throw new Exception("目标目录不是空目录：“" ~ 根目录 ~ "”。");
    }
    mkdirRecurse(根目录);
    mkdirRecurse(buildPath(根目录, "源"));
    mkdirRecurse(buildPath(根目录, "模块"));
    mkdirRecurse(buildPath(根目录, "测试"));

    auto 清单 =
        "{\n" ~
        "  \"项目\": {\n" ~
        "    \"名称\": \"" ~ 转义JSON(名称) ~ "\",\n" ~
        "    \"语言\": \"中文\",\n" ~
        "    \"入口\": \"源/主程序.雅\"\n" ~
        "  },\n" ~
        "  \"模块\": {\n" ~
        "    \"搜索路径\": [\"源\", \"模块\"]\n" ~
        "  },\n" ~
        "  \"测试\": {\n" ~
        "    \"入口\": \"测试/主程序.雅\"\n" ~
        "  }\n" ~
        "}\n";
    write(buildPath(根目录, "项目.json"), 清单);

    auto 入口 =
        "“项目入口”。\n" ~
        "输出“你好，雅言！”。\n";
    write(buildPath(根目录, "源", "主程序.雅"), 入口);

    auto 测试入口 =
        "“项目测试入口”。\n" ~
        "设结果（数）为二加三。\n" ~
        "以结果等于五求断言。\n";
    write(buildPath(根目录, "测试", "主程序.雅"), 测试入口);

    return 根目录;
}
