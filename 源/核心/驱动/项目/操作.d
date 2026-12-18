module 驱动.项目.操作;

import std.array : join;
import std.file : exists, isFile;
import std.path : setExtension, stripExtension;
import std.process : Config, spawnProcess, wait;
import std.stdio : stderr, stdin, stdout, writeln;

import 公共.目标模型 : 解析目标;
import 公共.构建模式 : 构建模式;
import 驱动.查找路径 : 搜索路径;
import 驱动.编译编排 : 编译任务, 编译到;
import 驱动.项目.依赖解析 : 项目自身模块路径, 项目包搜索路径;
import 驱动.项目包规则 : 项目包规则;
import 驱动.项目模型 : 项目配置;
import 驱动.项目缓存 : 项目摘要, 缓存有效, 写缓存;
import 驱动.裸机工具 : 裸机打包工具缺失;
import 驱动.裸机运行 : 包装裸机镜像;
import 后端.接口.编译后端 : 后端标识;

int 执行构建(项目配置 项目, string 入口, string 输出, string 类别,
    bool 强制, 构建模式 模式, string 目标 = "宿主",
    后端标识 后端 = 后端标识.原生, bool 静默 = false)
{
    auto 模式名 = 模式 == 构建模式.调试 ? "调试" :
        模式 == 构建模式.发布 ? "发布" : "标准";
    auto 模块路径 = 项目自身模块路径(项目) ~ 搜索路径(入口);
    auto 摘要 = 项目摘要(项目, 入口, 输出, 模式名, 模块路径, 目标, 后端);
    if (!强制 && 缓存有效(项目, 输出, 类别, 摘要, 目标))
    {
        if (!静默)
            writeln("已是最新：" ~ 输出);
        return 0;
    }

    编译任务 任务;
    任务.源文件 = 入口;
    任务.输出 = 输出;
    任务.模块路径 = 模块路径;
    任务.包搜索路径 = 项目包搜索路径(项目);
    任务.语言 = 项目.语言;
    任务.模式 = 模式;
    任务.包规则表 = 项目包规则(项目);
    任务.根包名 = 项目.名称;
    任务.目标名 = 目标;
    任务.后端 = 后端;
    任务.静默 = 静默;
    auto 状态 = 编译到(任务);
    if (状态 == 0 && 目标 == "裸机")
    {
        auto 缺失 = 裸机打包工具缺失();
        if (缺失.length > 0)
        {
            if (!静默)
                writeln("未找到" ~ 缺失.join("、") ~
                    "，已生成裸机 ELF，可稍后安装工具用于打包启动镜像。");
        }
        else
        {
            auto 镜像 = setExtension(输出, "iso");
            状态 = 包装裸机镜像(输出, 镜像);
            if (状态 == 0 && !静默)
                writeln("已生成裸机镜像：" ~ 镜像);
        }
    }
    if (状态 == 0)
        写缓存(项目, 类别, 摘要);
    return 状态;
}

string 目标输出(string 输出, string 目标名)
{
    auto 目标 = 解析目标(目标名);
    return stripExtension(输出) ~ 目标.后缀;
}

int 运行程序(项目配置 项目, string 输出, string[] 参数)
{
    if (!exists(输出) || !isFile(输出))
    {
        stderr.writeln("找不到可执行文件：" ~ 输出);
        return 1;
    }
    try
    {
        stdout.flush();
        stderr.flush();
        auto 进程 = spawnProcess([输出] ~ 参数, stdin, stdout, stderr, null, Config.none, 项目.根目录);
        return wait(进程);
    }
    catch (Exception e)
    {
        throw new Exception("无法运行“" ~ 输出 ~ "”：" ~ e.msg);
    }
}
