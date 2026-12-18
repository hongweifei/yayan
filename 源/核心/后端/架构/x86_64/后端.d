module 后端.架构.x86_64.后端;

import 后端.接口.映像材料;
import 公共.目标模型 : 架构类型, 系统类型, 格式类型;
import 后端.中间表示.基础;
import 后端.中间表示.指令;
import 后端.中间表示.模块 : 中间模块, 中间函数, 函数模式, 外部函数声明, 槽位信息;
import 后端.中间表示.标量类型;
import 后端.架构.x86_64.编码器;
import 后端.架构.x86_64.实现.生成器 : 生成器部分;
import 后端.架构.x86_64.实现.函数发射 : 函数发射部分;
import 后端.架构.x86_64.实现.调用 : 调用部分;
import 后端.架构.x86_64.实现.指令发射 : 指令发射部分;
import 后端.架构.x86_64.实现.浮点辅助 : 浮点辅助部分;
import 后端.公共.目标校验 : 校验目标;
import 后端.公共.编码工具;
import 后端.公共.导入规划;
import 后端.公共.槽位布局;
import 后端.公共.调用布局;
import 后端.公共.寄存器分配 : 寄存器分配计划, 规划寄存器分配;
import 后端.公共.裸机布局 : 共享裸机装载基址 = 裸机装载基址,
    共享裸机堆偏移 = 裸机堆偏移,
    共享裸机堆大小 = 裸机堆大小,
    共享裸机栈大小 = 裸机栈大小;

private immutable 寄存器[6] 原始参数寄存器 = [
    寄存器.rdi, 寄存器.rsi, 寄存器.rdx, 寄存器.rcx, 寄存器.r8, 寄存器.r9
];

private immutable 寄存器[6] 系统参数寄存器 = [
    寄存器.rdi, 寄存器.rsi, 寄存器.rdx, 寄存器.r10, 寄存器.r8, 寄存器.r9
];

private immutable 寄存器[4] 视窗整数寄存器 = [
    寄存器.rcx, 寄存器.rdx, 寄存器.r8, 寄存器.r9
];

private immutable 寄存器[6] 系统整数寄存器 = [
    寄存器.rdi, 寄存器.rsi, 寄存器.rdx, 寄存器.rcx, 寄存器.r8, 寄存器.r9
];

private immutable 寄存器[5] 热槽寄存器池 = [
    寄存器.rbx, 寄存器.r12, 寄存器.r13, 寄存器.r14, 寄存器.r15
];

private class x86_64生成器
{
    const 中间模块* 模块;
    系统类型 系统;
    格式类型 格式;
    编码器 编;

    文本常量[] 文本表;
    全局变量[] 全局表;
    外部导入[] 导入表;
    修正记录[] 修正表;
    函数条目[] 函数表;
    uint[string] 文本查找表;

    uint 初始化索引 = uint.max;
    uint 设置参数索引 = uint.max;
    uint 关闭索引 = uint.max;
    uint 进入函数索引 = uint.max;
    uint 设置位置索引 = uint.max;
    uint 离开函数索引 = uint.max;
    uint 入口函数索引 = uint.max;

    int[] 外部导入索引表;
    bool 有外部调用;
    uint 刷新导入索引 = uint.max;

    ulong[] 浮点余调用点;
    ulong[] 浮点幂调用点;
    ulong 浮点余辅助偏移;
    ulong 浮点幂辅助偏移;

    // 当前函数状态。
    long[] 槽位偏移表;
    ulong 帧大小;
    ulong 保存区大小;
    ulong 总栈帧大小;
    寄存器分配计划 寄存器计划;
    uint 内部标号计数;
    uint 当前函数体标号;
    bool[] 当前尾调用集;
    bool 当前发射诊断;
    bool 有上次位置;
    string 上次文件;
    int 上次行;
    int 上次列;

    this(const 中间模块* 模块, 系统类型 系统, 格式类型 格式)
    {
        this.模块 = 模块;
        this.系统 = 系统;
        this.格式 = 格式;
    }

    mixin 生成器部分;
    mixin 函数发射部分;
    mixin 调用部分;
    mixin 指令发射部分;
    mixin 浮点辅助部分;
}

/// 把中间表示模块编译为 x86_64 映像材料。
映像材料 生成x86_64映像(ref const 中间模块 模块, 系统类型 系统, 格式类型 格式,
    ulong 装载基址 = 0)
{
    校验目标(架构类型.x86_64, 系统, 格式);

    ulong 基址 = 装载基址;
    if (基址 == 0)
    {
        switch (系统)
        {
            case 系统类型.windows: 基址 = 0x140000000UL; break;
            case 系统类型.linux: 基址 = 0x400000UL; break;
            case 系统类型.baremetal: 基址 = 共享裸机装载基址; break;
            case 系统类型.macos: 基址 = 0x100000000UL; break;
            default:
                throw new Exception("x86_64 后端：未知系统类型。");
        }
    }

    auto 生成器 = new x86_64生成器(&模块, 系统, 格式);
    映像材料 材料;
    生成器.生成全部(材料, 基址);
    return 材料;
}
