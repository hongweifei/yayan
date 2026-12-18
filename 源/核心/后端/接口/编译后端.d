module 后端.接口.编译后端;

import std.algorithm.searching : canFind;
import std.array : join;
import std.string : toLower;

import 公共.目标模型 : 编译目标, 架构类型, 系统类型, 格式类型, 映射架构, 映射系统, 映射格式;
import 公共.构建模式 : 构建模式;
import 后端.中间表示.模块 : 中间模块;
import 后端.公共.目标校验 : 目标组合;

/// 类型安全的编译后端标识。原生后端已内置，LLVM 标识已可解析但当前未注册实现。
enum 后端标识 : ubyte
{
    原生,
    LLVM,
}

/// 后端的规范中文名称。
string 后端规范名(后端标识 标识)
{
    final switch (标识)
    {
        case 后端标识.原生: return "原生";
        case 后端标识.LLVM: return "LLVM";
    }
}

/// 后端在命令行上的英文别名。
string 后端英文别名(后端标识 标识)
{
    final switch (标识)
    {
        case 后端标识.原生: return "native";
        case 后端标识.LLVM: return "llvm";
    }
}

/// 后端标识的规范文本，与规范中文名称一致。
string 后端标识文本(后端标识 标识)
{
    return 后端规范名(标识);
}

/// 全部已知后端标识及其命令行英文别名，用于参数错误提示。
string 可用后端文本()
{
    string[] 名称;
    foreach (标识; [后端标识.原生, 后端标识.LLVM])
        名称 ~= 后端规范名(标识) ~ "（" ~ 后端英文别名(标识) ~ "）";
    return 名称.join("、");
}

/// 解析命令行或清单中的后端名称。中文规范名与英文别名都接受，ASCII 英文不区分大小写。
后端标识 解析后端标识(string 文本)
{
    auto 规范 = 文本.toLower;
    switch (规范)
    {
        case "原生":
        case "native":
            return 后端标识.原生;
        case "llvm":
            return 后端标识.LLVM;
        default:
            throw new Exception("未知的编译后端“" ~ 文本 ~ "”。可用后端：" ~ 可用后端文本() ~ "。");
    }
}

/// 后端能力描述。支持矩阵由精确的架构、系统与格式组合构成，
/// 避免独立列出架构、系统与格式后组合出未实现的目标。
struct 后端能力
{
    const(目标组合)[] 组合;
    bool 依赖外部工具链;
    string 说明;

    /// 是否支持裸机目标。
    bool 支持裸机() const
    {
        foreach (ref 项; 组合)
        {
            if (项.系统 == 系统类型.baremetal)
                return true;
        }
        return false;
    }

    /// 支持的架构集合。
    const(架构类型)[] 支持架构() const
    {
        架构类型[] 结果;
        foreach (ref 项; 组合)
        {
            if (!结果.canFind(项.架构))
                结果 ~= 项.架构;
        }
        return 结果;
    }

    /// 支持的系统集合。
    const(系统类型)[] 支持系统() const
    {
        系统类型[] 结果;
        foreach (ref 项; 组合)
        {
            if (!结果.canFind(项.系统))
                结果 ~= 项.系统;
        }
        return 结果;
    }

    /// 支持的格式集合。
    const(格式类型)[] 支持格式() const
    {
        格式类型[] 结果;
        foreach (ref 项; 组合)
        {
            if (!结果.canFind(项.格式))
                结果 ~= 项.格式;
        }
        return 结果;
    }

    /// 判断能力矩阵是否精确包含给定编译目标。
    bool 支持目标(const ref 编译目标 目标) const
    {
        const 架构 = 映射架构(目标.架构);
        const 系统 = 映射系统(目标.系统);
        const 格式 = 映射格式(目标.格式);
        foreach (ref 项; 组合)
        {
            if (项.架构 == 架构 && 项.系统 == 系统 &&
                项.格式 == 格式 && 项.裸机 == 目标.裸机)
                return true;
        }
        return false;
    }
}

/// 可替换编译后端接口。
///
/// 驱动完成前端分析、降级、合并、链接、校验与优化后，把统一的中间模块、编译目标与
/// 构建模式交给后端；后端返回最终可执行文件字节，由驱动统一写出并处理错误。
/// 原生后端直接生成机器码与可执行格式；未来的 LLVM 后端可在实现内部调用外部工具链。
interface 编译后端
{
    后端标识 标识() const;
    string 名称() const;
    string 说明() const;
    后端能力 能力() const;
    bool 支持目标(const 编译目标 目标) const;
    ubyte[] 生成可执行文件(ref const 中间模块 模块, ref const 编译目标 目标, 构建模式 模式);
}
