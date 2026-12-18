module 后端.原生.后端;

import 公共.目标模型 : 编译目标, 架构类型, 系统类型, 格式类型,
    映射架构, 映射系统, 映射格式;
import 公共.构建模式 : 构建模式;
import 后端.中间表示.模块 : 中间模块;
import 后端.接口.映像材料 : 映像材料;
import 后端.接口.编译后端 : 编译后端, 后端标识, 后端能力;
import 后端.公共.目标校验 : 原生支持组合;
import 后端.架构.x86_64.后端 : 生成x86_64映像;
import 后端.架构.aarch64.后端 : 生成AArch64映像;
import 后端.格式.PE : 写出PE;
import 后端.格式.ELF : 写出ELF;
import 后端.格式.MachO : 写出MachO;

private 映像材料 生成映像(const ref 中间模块 合并模块, 编译目标 目标)
{
    const 架构 = 映射架构(目标.架构);
    const 系统 = 映射系统(目标.系统);
    const 格式 = 映射格式(目标.格式);
    final switch (架构)
    {
        case 架构类型.x86_64:
            return 生成x86_64映像(合并模块, 系统, 格式, 0);
        case 架构类型.aarch64:
            return 生成AArch64映像(合并模块, 系统, 格式, 0);
    }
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

/// 自研原生编译后端：直接生成机器码并写出 PE/ELF/Mach-O，不依赖外部工具链。
final class 原生编译后端 : 编译后端
{
    override 后端标识 标识() const
    {
        return 后端标识.原生;
    }

    override string 名称() const
    {
        return "原生";
    }

    override string 说明() const
    {
        return "雅言自研原生后端：直接生成机器码与 PE/ELF/Mach-O 可执行文件，不依赖外部工具链。";
    }

    override 后端能力 能力() const
    {
        后端能力 结果;
        结果.组合 = 原生支持组合();
        结果.依赖外部工具链 = false;
        结果.说明 = "自研机器码生成与 PE/ELF/Mach-O 写出";
        return 结果;
    }

    override bool 支持目标(const 编译目标 目标) const
    {
        auto 能 = 能力();
        return 能.支持目标(目标);
    }

    override ubyte[] 生成可执行文件(ref const 中间模块 模块, ref const 编译目标 目标,
        构建模式 模式)
    {
        auto 能 = 能力();
        if (!能.支持目标(目标))
            throw new Exception("原生后端不支持目标“" ~ 目标.名 ~ "”。");
        auto 材料 = 生成映像(模块, 目标);
        return 写出映像(材料);
    }
}
