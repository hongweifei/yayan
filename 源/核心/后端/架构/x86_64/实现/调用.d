module 后端.架构.x86_64.实现.调用;

import 公共.目标模型 : 架构类型, 系统类型;
import 后端.中间表示.基础 : 槽位号, 无槽位, 无标号, 无函数, 函数索引,
    槽位类别;
import 后端.中间表示.标量类型 : 标量类型, 整数标量字节数;
import 后端.中间表示.指令 : 指令;
import 后端.中间表示.模块 : 中间函数, 函数模式;
import 后端.架构.x86_64.编码器 : 寄存器, 条件码;
import 后端.公共.调用布局 : 规划调用, 调用布局, 标量扩展方式, 取标量扩展方式;
import 后端.公共.编码工具 : 对齐向上;

mixin template 调用部分()
{
    void 刷新外部标准流()
    {
        if (刷新导入索引 == uint.max)
            throw new Exception("x86_64 后端：外部调用后缺少 fflush 导入索引。");
        // 保存全部 C ABI 标量返回寄存器（rax、rdx 与低 64 位 xmm0），
        // 追加 32 字节保持当前帧的 16 字节栈对齐，再调用 fflush(NULL)。
        编.减栈(32);
        编.存储字(寄存器.rsp, 0, 寄存器.rax);
        编.存储字(寄存器.rsp, 8, 寄存器.rdx);
        编.xmm到双精度(寄存器.rax, 0);
        编.存储字(寄存器.rsp, 16, 寄存器.rax);
        编.清零寄存器(寄存器.rdi);
        const ulong 字段 = 编.发出导入槽调用();
        添加导入槽修正(字段, 刷新导入索引);
        编.加载字(寄存器.rax, 寄存器.rsp, 16);
        编.双精度到xmm(0, 寄存器.rax);
        编.加载字(寄存器.rdx, 寄存器.rsp, 8);
        编.加载字(寄存器.rax, 寄存器.rsp, 0);
        编.加栈(32);
    }
    void 发射调用原始(const ref 指令 条)
    {
        const 函数索引 目标 = 条.目标函数索引;
        if (目标 == 无函数)
            throw new Exception("x86_64 后端：调用原始缺少目标函数索引。");
        const size_t 数量 = 条.参数槽位.length;
        foreach (i; 0 .. (数量 < 6 ? 数量 : 6))
            读入字槽(原始参数寄存器[i], 条.参数槽位[i]);
        const size_t 栈数量 = 数量 > 6 ? 数量 - 6 : 0;
        const ulong 栈大小 = 栈数量 > 0 ? 对齐向上(cast(ulong) 栈数量 * 8, 16) : 0;
        if (栈数量 > 0)
        {
            编.减栈(栈大小);
            foreach (k; 0 .. 栈数量)
            {
                读入字槽(寄存器.rax, 条.参数槽位[6 + k]);
                编.存储字(寄存器.rsp, cast(long)(8 * k), 寄存器.rax);
            }
        }
        const ulong 字段 = 编.发出调用相对();
        添加函数修正(字段, 目标);
        if (栈数量 > 0)
            编.加栈(栈大小);
        if (条.结果槽位 != 无槽位)
            写入字槽(条.结果槽位, 寄存器.rax);
    }

    void 发射调用值(const ref 指令 条)
    {
        const 函数索引 目标 = 条.目标函数索引;
        if (目标 == 无函数)
            throw new Exception("x86_64 后端：调用值缺少目标函数索引。");
        const size_t 数量 = 条.参数槽位.length;
        const ulong 临时大小 = cast(ulong) 数量 * 16;
        if (数量 > 0)
        {
            编.减栈(临时大小);
            foreach (k, 槽; 条.参数槽位)
            {
                const long 源偏移 = 槽偏移(槽);
                编.加载字(寄存器.rax, 寄存器.rbp, 源偏移);
                编.加载字(寄存器.rcx, 寄存器.rbp, 源偏移 + 8);
                编.存储字(寄存器.rsp, cast(long)(16 * k), 寄存器.rax);
                编.存储字(寄存器.rsp, cast(long)(16 * k + 8), 寄存器.rcx);
            }
            编.复制寄存器(寄存器.rdi, 寄存器.rsp);
        }
        else
        {
            编.清零寄存器(寄存器.rdi);
        }
        const ulong 字段 = 编.发出调用相对();
        添加函数修正(字段, 目标);
        if (数量 > 0)
            编.加栈(临时大小);
        if (条.结果槽位 != 无槽位)
        {
            const long 目标偏移 = 槽偏移(条.结果槽位);
            编.存储字(寄存器.rbp, 目标偏移, 寄存器.rax);
            编.存储字(寄存器.rbp, 目标偏移 + 8, 寄存器.rdx);
        }
    }

    /// 把 RAX 中的外部标量按 ABI 宽度归一化：窄整数符号扩展或零扩展至 64 位，
    /// 真伪规范为 0/1；长整数、地址、裸指针与任意机器字保持不变。
    void 规范化外部标量(标量类型 类型)
    {
        switch (取标量扩展方式(类型))
        {
            case 标量扩展方式.符号扩展:
                switch (整数标量字节数(类型))
                {
                    case 1:
                        编.符号扩展字节自(寄存器.rax, 寄存器.rax);
                        break;
                    case 2:
                        编.符号扩展半字自(寄存器.rax, 寄存器.rax);
                        break;
                    case 4:
                        编.符号扩展双字自(寄存器.rax);
                        break;
                    default:
                        break;
                }
                break;
            case 标量扩展方式.零扩展:
                switch (整数标量字节数(类型))
                {
                    case 1:
                        编.零扩展字节自(寄存器.rax, 寄存器.rax);
                        break;
                    case 2:
                        编.零扩展半字自(寄存器.rax, 寄存器.rax);
                        break;
                    case 4:
                        编.零扩展双字自(寄存器.rax);
                        break;
                    default:
                        break;
                }
                break;
            case 标量扩展方式.真伪归一化:
                编.测试寄存器(寄存器.rax, 寄存器.rax);
                编.条件置字节(寄存器.rax, 条件码.不等于);
                编.零扩展字节自(寄存器.rax, 寄存器.rax);
                break;
            case 标量扩展方式.无:
            default:
                break;
        }
    }

    void 发射调用外部(const ref 指令 条)
    {
        if (条.外部索引 >= 模块.外部函数声明表.length)
            throw new Exception("x86_64 后端：外部函数声明索引越界。");
        const ref 声明 = 模块.外部函数声明表[条.外部索引];
        if (声明.是系统调用 || 声明.符号名 == "__syscall")
            throw new Exception("x86_64 后端：系统调用外部声明应降级为系统调用指令。");
        if (外部导入索引表[条.外部索引] < 0)
            throw new Exception("x86_64 后端：外部函数未生成导入条目。");

        const size_t 数量 = 条.参数槽位.length;
        标量类型[] 参数类型 = new 标量类型[数量];
        foreach (i; 0 .. 数量)
            参数类型[i] = i < 声明.参数类型.length
                ? 声明.参数类型[i] : 标量类型.任意;
        const 调用布局 布局 = 规划调用(架构类型.x86_64, 系统, 参数类型);

        if (布局.栈区大小 > 0)
            编.减栈(布局.栈区大小);
        foreach (i, 槽; 条.参数槽位)
        {
            const 标量类型 类型 = 参数类型[i];
            读入字槽(寄存器.rax, 槽);
            if (类型 != 标量类型.数值)
                规范化外部标量(类型);
            else
            {
                if (布局.参数[i].上栈)
                    编.存储字(寄存器.rsp, cast(long) 布局.参数[i].栈偏移,
                        寄存器.rax);
                else
                    编.双精度到xmm(cast(ubyte) 布局.参数[i].寄存器序号,
                        寄存器.rax);
                continue;
            }
            if (布局.参数[i].上栈)
                编.存储字(寄存器.rsp, cast(long) 布局.参数[i].栈偏移, 寄存器.rax);
            else
            {
                const 寄存器 目标寄存器 = 系统 == 系统类型.windows
                    ? 视窗整数寄存器[布局.参数[i].寄存器序号]
                    : 系统整数寄存器[布局.参数[i].寄存器序号];
                编.复制寄存器(目标寄存器, 寄存器.rax);
            }
        }
        // SysV 可变参数约定要求 al 为使用的向量寄存器数；非可变函数忽略该寄存器。
        if (布局.设置浮点计数标记)
            编.移动立即数32(寄存器.rax, 布局.浮点寄存器数);
        const ulong 字段 = 编.发出导入槽调用();
        添加导入槽修正(字段, cast(ulong) 外部导入索引表[条.外部索引]);
        if (布局.栈区大小 > 0)
            编.加栈(布局.栈区大小);
        if (系统 == 系统类型.linux || 系统 == 系统类型.macos)
            刷新外部标准流();

        if (条.结果槽位 == 无槽位)
            return;
        switch (声明.返回类型)
        {
            case 标量类型.空:
                return;
            case 标量类型.数值:
                编.xmm到双精度(寄存器.rax, 0);
                写入字槽(条.结果槽位, 寄存器.rax);
                break;
            default:
                规范化外部标量(声明.返回类型);
                写入字槽(条.结果槽位, 寄存器.rax);
                break;
        }
    }

    void 发射自尾跳转(const ref 指令 条, const ref 中间函数 函数)
    {
        const size_t 数量 = 条.参数槽位.length;
        if (函数.模式 == 函数模式.值)
        {
            const ulong 临时大小 = cast(ulong) 数量 * 16;
            if (数量 > 0)
            {
                编.减栈(临时大小);
                foreach (k, 槽; 条.参数槽位)
                {
                    const long 偏移 = 槽偏移(槽);
                    编.加载字(寄存器.rax, 寄存器.rbp, 偏移);
                    编.加载字(寄存器.rcx, 寄存器.rbp, 偏移 + 8);
                    编.存储字(寄存器.rsp, cast(long)(16 * k), 寄存器.rax);
                    编.存储字(寄存器.rsp, cast(long)(16 * k + 8), 寄存器.rcx);
                }
            }
            编.清零寄存器(寄存器.rax);
            foreach (i, 信息; 函数.槽位表)
            {
                if (信息.类别 != 槽位类别.值)
                    continue;
                const long 偏移 = 槽位偏移表[i];
                编.存储字(寄存器.rbp, 偏移, 寄存器.rax);
                编.存储字(寄存器.rbp, 偏移 + 8, 寄存器.rax);
            }
            if (数量 > 0)
            {
                foreach (k, 槽; 函数.参数槽位)
                {
                    const long 目标偏移 = 槽偏移(槽);
                    编.加载字(寄存器.rax, 寄存器.rsp, cast(long)(16 * k));
                    编.存储字(寄存器.rbp, 目标偏移, 寄存器.rax);
                    编.加载字(寄存器.rax, 寄存器.rsp, cast(long)(16 * k + 8));
                    编.存储字(寄存器.rbp, 目标偏移 + 8, 寄存器.rax);
                }
                编.加栈(临时大小);
            }
        }
        else
        {
            if (数量 > 0)
            {
                const ulong 临时大小 = 对齐向上(cast(ulong) 数量 * 8, 16);
                编.减栈(临时大小);
                foreach (k, 槽; 条.参数槽位)
                {
                    读入字槽(寄存器.rax, 槽);
                    编.存储字(寄存器.rsp, cast(long)(8 * k), 寄存器.rax);
                }
                foreach (k, 槽; 函数.参数槽位)
                {
                    编.加载字(寄存器.rax, 寄存器.rsp, cast(long)(8 * k));
                    写入字槽(槽, 寄存器.rax);
                }
                编.加栈(临时大小);
            }
        }
        编.跳转标号(当前函数体标号);
    }
}
