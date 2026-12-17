module 公共.外部命令;

import std.file : exists, mkdirRecurse;
import std.process : Config, environment, execute;
import std.string : strip;

/// 外部命令的退出状态与合并输出。
struct 命令结果
{
    int 状态;
    string 输出;
}

/// 把临时目录写入环境变量并确保目录存在。
void 设置临时目录(ref string[string] 环境, string 临时目录)
{
    if (临时目录.length > 0 && !exists(临时目录))
        mkdirRecurse(临时目录);
    环境["TEMP"] = 临时目录;
    环境["TMP"] = 临时目录;
}

/// 复制当前环境（或给定基础环境）并把临时目录指向指定目录。
string[string] 临时目录环境(string 临时目录, string[string] 基础环境 = null)
{
    auto 环境 = 基础环境 is null ? environment.toAA : 基础环境.dup;
    设置临时目录(环境, 临时目录);
    return 环境;
}

/// 执行外部命令并收集输出，不因非零退出码抛出异常。
命令结果 运行命令(string[] 命令, string 工作目录 = null, string[string] 环境 = null)
{
    auto 结果 = execute(命令, 环境, Config.none, size_t.max, 工作目录);
    return 命令结果(结果.status, 结果.output);
}

/// 执行外部命令；非零退出码时抛出带说明和输出的异常。
string 执行命令(string[] 命令, string 工作目录, string 说明,
    string[string] 环境 = null)
{
    auto 结果 = 运行命令(命令, 工作目录, 环境);
    if (结果.状态 != 0)
        throw new Exception(说明 ~ "：" ~ 结果.输出.strip);
    return 结果.输出;
}
