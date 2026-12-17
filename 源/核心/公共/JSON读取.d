module 公共.JSON读取;

import std.json : JSONType, JSONValue;

/// 读取 JSON 对象，类型不符时按前缀报告错误。
JSONValue[string] 取JSON对象(JSONValue 值, string 名称, string 前缀 = "")
{
    if (值.type != JSONType.object)
        throw new Exception(前缀 ~ "“" ~ 名称 ~ "”应为对象。");
    return 值.object;
}

/// 读取 JSON 字符串字段；必填缺失或类型不符时按前缀报告错误。
string 取JSON字符串(JSONValue[string] 对象, string 键, string 默认值 = "",
    bool 必填 = false, string 前缀 = "", string 缺少前缀 = "")
{
    if (!(键 in 对象))
    {
        if (必填)
        {
            const 缺项前缀 = 缺少前缀.length > 0 ? 缺少前缀 : 前缀;
            throw new Exception(缺项前缀 ~ "缺少“" ~ 键 ~ "”。");
        }
        return 默认值;
    }
    auto 值 = 对象[键];
    if (值.type != JSONType.string)
        throw new Exception(前缀 ~ "“" ~ 键 ~ "”应为字符串。");
    return 值.str;
}

/// 读取 JSON 字符串数组字段，类型不符时按前缀报告错误。
string[] 取JSON字符串数组(JSONValue[string] 对象, string 键, string 前缀 = "")
{
    if (!(键 in 对象))
        return [];
    auto 值 = 对象[键];
    if (值.type != JSONType.array)
        throw new Exception(前缀 ~ "“" ~ 键 ~ "”应为字符串数组。");
    string[] 结果;
    foreach (项; 值.array)
    {
        if (项.type != JSONType.string)
            throw new Exception(前缀 ~ "“" ~ 键 ~ "”的每一项都应为字符串。");
        结果 ~= 项.str;
    }
    return 结果;
}
