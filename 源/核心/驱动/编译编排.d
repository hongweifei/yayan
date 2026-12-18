module 驱动.编译编排;

import std.file : exists, mkdirRecurse, write;
import std.path : dirName;
import std.stdio : stderr, writeln;

import 公共.诊断 : 诊断错误, 诊断集合;
import 前端.编译状态 : 包规则;
import 公共.构建模式 : 构建模式;
import 公共.目标模型 : 编译目标, 解析目标;
import 驱动.编译流水线 : 构建最终模块;
import 后端.接口.编译后端 : 编译后端, 后端标识;
import 后端.注册表 : 后端注册表;
import 后端.内置 : 创建内置后端注册表;

/// 一次编译任务的完整输入。后端默认原生，注册表为空时使用内置注册表。
struct 编译任务
{
    string 源文件;
    string 输出;
    string[] 模块路径;
    string[][string] 包搜索路径;
    string 语言 = "中文";
    构建模式 模式 = 构建模式.标准;
    包规则[string] 包规则表;
    string 根包名 = "";
    string 目标名 = "宿主";
    后端标识 后端 = 后端标识.原生;
    /// 测试或嵌入方可以注入自定义注册表；为空时使用内置注册表。
    后端注册表 注册表;
    /// 为真时不向标准输出打印构建成功提示；错误诊断仍写到标准错误。
    bool 静默;
}

/// 按任务选择的后端把源码编译为可执行文件。
///
/// 负责目标解析、后端查找与能力校验、共享中间表示管线、调用后端生成字节、
/// 统一写出文件与错误处理。返回进程退出码。
int 编译到(编译任务 任务)
{
    if (!exists(任务.源文件))
    {
        stderr.writeln("找不到源文件：" ~ 任务.源文件);
        return 1;
    }

    try
    {
        auto 目标 = 解析目标(任务.目标名);
        auto 注册表 = 任务.注册表 !is null ? 任务.注册表 : 创建内置后端注册表();
        auto 后端 = 注册表.查找(任务.后端);
        if (!后端.支持目标(目标))
            throw new Exception("后端‘" ~ 后端.名称() ~ "’不支持目标“" ~ 目标.名 ~ "”。");

        auto 合并 = 构建最终模块(任务.源文件, 任务.模块路径, 任务.包搜索路径,
            任务.语言, 任务.模式, 任务.包规则表, 任务.根包名, 目标);
        auto 字节 = 后端.生成可执行文件(合并, 目标, 任务.模式);

        const 输出目录 = dirName(任务.输出);
        try
        {
            if (输出目录.length > 0 && !exists(输出目录))
                mkdirRecurse(输出目录);
            write(任务.输出, 字节);
        }
        catch (Exception e)
        {
            throw new Exception("无法写入可执行文件“" ~ 任务.输出 ~ "”：" ~ e.msg);
        }

        if (!任务.静默)
            writeln("已生成可执行文件：" ~ 任务.输出);
        return 0;
    }
    catch (诊断集合 e)
    {
        throw e;
    }
    catch (诊断错误 e)
    {
        throw e;
    }
    catch (Exception e)
    {
        stderr.writeln(e.msg);
        return 1;
    }
}
