module 主程序;

import std.stdio;

import 驱动.命令行;
import 驱动.流水线;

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
        auto 命令 = 参数[1];
        switch (命令)
        {
            case "编译":
            case "构建":
                return 命令编译(参数[2 .. $]);
            case "转译":
                return 命令转译(参数[2 .. $]);
            case "语法树":
                return 命令语法树(参数[2 .. $]);
            case "版本":
            case "--版本":
                writeln("雅言编译器 " ~ 版本号);
                return 0;
            case "帮助":
            case "--帮助":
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
