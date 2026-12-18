module 驱动.原生编译;

import std.file : exists, mkdirRecurse, write;
import std.path : dirName;
import std.stdio : stderr, writeln;

import 公共.诊断 : 诊断错误, 诊断集合;
import 前端.编译状态 : 包规则;
import 驱动.构建模式 : 构建模式;
import 公共.目标模型 : 编译目标, 解析目标, 映射系统, 映射格式, 格式类型;
import 驱动.原生流水线 : 构建最终模块;
import 后端.中间表示.模块 : 中间模块;
import 后端.接口.映像材料 : 映像材料;
import 后端.架构.x86_64.后端 : 生成x86_64映像;
import 后端.架构.aarch64.后端 : 生成AArch64映像;
import 后端.格式.PE : 写出PE;
import 后端.格式.ELF : 写出ELF;
import 后端.格式.MachO : 写出MachO;

private 映像材料 生成映像(const ref 中间模块 合并模块, 编译目标 目标)
{
    const 系统 = 映射系统(目标.系统);
    const 格式 = 映射格式(目标.格式);
    if (目标.架构 == "x86_64")
        return 生成x86_64映像(合并模块, 系统, 格式, 0);
    if (目标.架构 == "aarch64")
        return 生成AArch64映像(合并模块, 系统, 格式, 0);
    throw new Exception("原生编译：不支持的目标架构“" ~ 目标.架构 ~ "”。");
}

private ubyte[] 写出映像(const ref 映像材料 材料)
{
    final switch (材料.格式)
    {
        case 格式类型.PE32Plus: return 写出PE(材料);
        case 格式类型.ELF64: return 写出ELF(材料);
        case 格式类型.MachO64: return 写出MachO(材料);
    }
}

/// 用自研原生流水线把源码编译为目标平台可执行文件，不依赖外部工具链。
int 编译原生(string 源文件, string 输出, string[] 模块路径,
    string[][string] 包搜索路径 = null, string 语言 = "中文",
    构建模式 模式 = 构建模式.标准, 包规则[string] 包规则表 = null,
    string 根包名 = "", string 编译目标名 = "宿主")
{
    if (!exists(源文件))
    {
        stderr.writeln("找不到源文件：" ~ 源文件);
        return 1;
    }

    try
    {
        auto 目标 = 解析目标(编译目标名);
        auto 合并 = 构建最终模块(源文件, 模块路径, 包搜索路径, 语言, 模式,
            包规则表, 根包名, 目标);

        auto 材料 = 生成映像(合并, 目标);
        auto 字节 = 写出映像(材料);

        const 输出目录 = dirName(输出);
        try
        {
            if (输出目录.length > 0 && !exists(输出目录))
                mkdirRecurse(输出目录);
            write(输出, 字节);
        }
        catch (Exception e)
        {
            throw new Exception("无法写入可执行文件“" ~ 输出 ~ "”：" ~ e.msg);
        }

        writeln("已生成可执行文件：" ~ 输出);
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
