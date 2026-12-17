module 测试.公共.项目夹具;

import 公共.文件系统 : 复制目录树;
import 测试.公共.运行环境 : 结果, 执行, 雅言;

void 复制目录(string 源, string 目标)
{
    复制目录树(源, 目标);
}

结果 运行项目(string 目录, string 命令, string[] 参数 = [])
{
    return 执行([雅言, 命令] ~ 参数, 目录);
}
