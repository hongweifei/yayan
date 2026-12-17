module 入口.主程序;

import std.stdio;

import 公共.版本 : 版本号;
import 驱动.命令行;
import 驱动.流水线;
import 驱动.项目命令;

int main(string[] 参数)
{
    初始化控制台();
    if (参数.length < 2)
    {
        打印帮助();
        return 0;
    }

    try
    {
        auto 命令 = 规范命令名(参数[1]);
        switch (命令)
        {
            case "编译":
                return 命令编译(参数[2 .. $]);
            case "构建":
                return 命令构建(参数[2 .. $]);
            case "运行":
                return 命令运行(参数[2 .. $]);
            case "测试":
                return 命令测试(参数[2 .. $]);
            case "清理":
                return 命令清理(参数[2 .. $]);
            case "锁定":
                return 命令锁定(参数[2 .. $]);
            case "新建":
                return 命令新建(参数[2 .. $]);
            case "检查":
                return 命令检查(参数[2 .. $]);
            case "检查项目":
                return 命令检查项目(参数[2 .. $]);
            case "转译":
                return 命令转译(参数[2 .. $]);
            case "语法树":
                return 命令语法树(参数[2 .. $]);
            case "版本":
            case "--版本":
            case "--version":
            case "-v":
                writeln("雅言编译器 " ~ 版本号);
                return 0;
            case "帮助":
            case "--帮助":
            case "--help":
            case "-h":
                打印帮助();
                return 0;
            default:
                return 命令编译(参数[1 .. $]);
        }
    }
    catch (Exception e)
    {
        stderr.writeln(e.msg);
        return 1;
    }
}
