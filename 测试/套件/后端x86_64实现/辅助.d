module 测试.套件.后端x86_64实现.辅助;

import std.file : exists, mkdirRecurse, remove, write;
import std.format : format;
import std.math : isInfinity, isNaN;
import std.path : buildPath;
import std.process : Config, execute;
import std.stdio : writefln;

import core.stdc.math : cfmod = fmod, cpow = pow;

import 测试.支持 : 断言, 临时;
import 测试.格式校验;

import 公共.目标模型 : 系统类型, 格式类型;
import 后端.接口.映像材料;
import 后端.中间表示.基础;
import 后端.中间表示.标量类型;
import 后端.中间表示.指令;
import 后端.中间表示.模块;
import 后端.中间表示.链接 : 链接模块;
import 后端.中间表示.链接契约 : 链接契约;
import 后端.架构.x86_64.编码器;
import 后端.架构.x86_64.后端 : 生成x86_64映像;
import 后端.格式.PE : 写出PE;
import 后端.格式.ELF : 写出ELF;
import 后端.格式.MachO : 写出MachO;

version (Windows)
{
    import core.sys.windows.windows : MEM_COMMIT, MEM_RELEASE, MEM_RESERVE,
        PAGE_EXECUTE_READWRITE, VirtualAlloc, VirtualFree;
}

ulong 读小端64(const(ubyte)[] 数据, size_t 偏移)
{
    ulong 值 = 0;
    foreach (i; 0 .. 8)
        值 |= cast(ulong) 数据[偏移 + i] << (8 * i);
    return 值;
}

uint 读小端32(const(ubyte)[] 数据, size_t 偏移)
{
    uint 值 = 0;
    foreach (i; 0 .. 4)
        值 |= cast(uint) 数据[偏移 + i] << (8 * i);
    return 值;
}

size_t 查找字节模式(const(ubyte)[] 数据, const(ubyte)[] 模式)
{
    if (模式.length == 0 || 模式.length > 数据.length)
        return size_t.max;
    foreach (起; 0 .. 数据.length - 模式.length + 1)
    {
        bool 相同 = true;
        foreach (i; 0 .. 模式.length)
        {
            if (数据[起 + i] != 模式[i])
            {
                相同 = false;
                break;
            }
        }
        if (相同)
            return 起;
    }
    return size_t.max;
}

槽位信息 字槽(uint 编号)
{
    槽位信息 信息;
    信息.编号 = 编号;
    信息.类别 = 槽位类别.字;
    return 信息;
}

槽位信息 值槽(uint 编号)
{
    槽位信息 信息;
    信息.编号 = 编号;
    信息.类别 = 槽位类别.值;
    return 信息;
}

int 十六进制值(char 字符)
{
    if (字符 >= '0' && 字符 <= '9')
        return 字符 - '0';
    if (字符 >= 'a' && 字符 <= 'f')
        return 字符 - 'a' + 10;
    if (字符 >= 'A' && 字符 <= 'F')
        return 字符 - 'A' + 10;
    return -1;
}

ubyte[] 十六进制(string 文本)
{
    ubyte[] 结果;
    int 高位 = -1;
    foreach (字符; 文本)
    {
        if (字符 == ' ' || 字符 == '\n' || 字符 == '\t')
            continue;
        const int 值 = 十六进制值(字符);
        if (值 < 0)
            throw new Exception("测试：非法十六进制字符。");
        if (高位 < 0)
            高位 = 值;
        else
        {
            结果 ~= cast(ubyte)((高位 << 4) | 值);
            高位 = -1;
        }
    }
    if (高位 >= 0)
        throw new Exception("测试：十六进制文本长度为奇数。");
    return 结果;
}

string 显示字节(const(ubyte)[] 数据)
{
    string 结果;
    foreach (值; 数据)
        结果 ~= format("%02X ", 值);
    return 结果;
}

void 断言字节前缀(const(ubyte)[] 实际, const(ubyte)[] 期望, string 说明)
{
    bool 相同 = 实际.length >= 期望.length;
    if (相同)
    {
        foreach (i; 0 .. 期望.length)
        {
            if (实际[i] != 期望[i])
            {
                相同 = false;
                break;
            }
        }
    }
    size_t 显示长 = 实际.length < 期望.length ? 实际.length : 期望.length;
    断言(相同, 说明 ~ "：实际 " ~ 显示字节(实际[0 .. 显示长]) ~
        "期望 " ~ 显示字节(期望));
}

void 断言字节段(const(ubyte)[] 数据, size_t 起点, string 期望文本, string 说明)
{
    const 期望 = 十六进制(期望文本);
    if (起点 + 期望.length > 数据.length)
    {
        断言(false, 说明 ~ "：代码长度不足。");
        return;
    }
    断言字节前缀(数据[起点 .. $], 期望, 说明);
}

bool 包含字节(const(ubyte)[] 数据, const(ubyte)[] 模式)
{
    if (模式.length == 0 || 模式.length > 数据.length)
        return false;
    foreach (起; 0 .. 数据.length - 模式.length + 1)
    {
        bool 相同 = true;
        foreach (i; 0 .. 模式.length)
        {
            if (数据[起 + i] != 模式[i])
            {
                相同 = false;
                break;
            }
        }
        if (相同)
            return true;
    }
    return false;
}

void 断言包含字节(const(ubyte)[] 数据, string 模式文本, string 说明)
{
    断言(包含字节(数据, 十六进制(模式文本)), 说明);
}

中间函数 构造空入口()
{
    中间函数 入口;
    入口.函数键 = "__入口";
    入口.显示名 = "入口";
    入口.模式 = 函数模式.值;
    入口.槽位表 = [值槽(0)];
    入口.返回槽位 = 0;
    入口.指令表 = [指令.值置空(0), 指令.返回(0)];
    return 入口;
}

中间模块 构造空模块()
{
    中间模块 模块;
    模块.入口函数键 = "__入口";
    模块.函数表 = [构造空入口()];
    return 模块;
}

private string 现有钩子键(const ref 中间模块 模块, string 键)
{
    return 查找函数索引(模块, 键) >= 0 ? 键 : "";
}

/// 将测试模块按现有约定钩子键链接，供后端读取入口索引、目标函数索引和模块钩子。
void 确保链接测试模块(ref 中间模块 模块)
{
    if (模块.状态 == 链接状态.已链接)
        return;
    链接契约 契约;
    契约.初始化 = 现有钩子键(模块, "运行库·初始化");
    契约.设置参数 = 现有钩子键(模块, "运行库·设置参数");
    契约.关闭 = 现有钩子键(模块, "运行库·关闭");
    契约.进入函数 = 现有钩子键(模块, "运行库·进入函数");
    契约.离开函数 = 现有钩子键(模块, "运行库·离开函数");
    契约.设置位置 = 现有钩子键(模块, "运行库·设置位置");
    契约.作用域标记 = 现有钩子键(模块, "运行库·作用域标记");
    契约.作用域绑定 = 现有钩子键(模块, "运行库·作用域绑定");
    契约.作用域释放 = 现有钩子键(模块, "运行库·作用域释放");
    契约.注册全局 = 现有钩子键(模块, "运行库·注册全局");
    链接模块(模块, 契约);
}

/// 链接测试模块后生成映像；显式链接或配置钩子字段的模块保持原链接结果。
映像材料 生成测试映像(ref 中间模块 模块, 系统类型 系统, 格式类型 格式,
    ulong 装载基址 = 0)
{
    确保链接测试模块(模块);
    return 生成x86_64映像(模块, 系统, 格式, 装载基址);
}

// 编码器直接字节断言。
// 槽位布局与若干 IR 指令的逐字节断言。
映像材料 单指令材料(槽位信息[] 槽表, 指令 条,
    系统类型 系统 = 系统类型.windows, 格式类型 格式 = 格式类型.PE32Plus)
{
    中间模块 模块;
    模块.入口函数键 = "__入口";
    中间函数 测试;
    测试.函数键 = "测试";
    测试.显示名 = "测试";
    测试.模式 = 函数模式.原始;
    测试.槽位表 = 槽表;
    测试.指令表 = [条];
    模块.函数表 = [测试, 构造空入口()];
    return 生成测试映像(模块, 系统, 格式);
}

const(ubyte)[] 取函数代码(const ref 映像材料 材料, size_t 索引)
{
    const ulong 起 = 材料.函数表[索引].偏移;
    const ulong 终 = 索引 + 1 < 材料.函数表.length
        ? 材料.函数表[索引 + 1].偏移 : 材料.代码.length;
    return 材料.代码[cast(size_t) 起 .. cast(size_t) 终];
}
槽位信息 参数字槽(uint 编号)
{
    槽位信息 信息 = 字槽(编号);
    信息.是参数 = true;
    return 信息;
}

中间函数 造一元原始(string 名, 指令 条)
{
    中间函数 函数;
    函数.函数键 = 名;
    函数.显示名 = 名;
    函数.模式 = 函数模式.原始;
    函数.槽位表 = [参数字槽(0), 字槽(1)];
    函数.参数槽位 = [0];
    函数.返回槽位 = 1;
    函数.指令表 = [条, 指令.返回(1)];
    return 函数;
}

中间函数 造二元原始(string 名, 指令 条)
{
    中间函数 函数;
    函数.函数键 = 名;
    函数.显示名 = 名;
    函数.模式 = 函数模式.原始;
    函数.槽位表 = [参数字槽(0), 参数字槽(1), 字槽(2)];
    函数.参数槽位 = [0, 1];
    函数.返回槽位 = 2;
    函数.指令表 = [条, 指令.返回(2)];
    return 函数;
}

中间函数 造二元无返回原始(string 名, 指令 条)
{
    中间函数 函数;
    函数.函数键 = 名;
    函数.显示名 = 名;
    函数.模式 = 函数模式.原始;
    函数.槽位表 = [参数字槽(0), 参数字槽(1)];
    函数.参数槽位 = [0, 1];
    函数.指令表 = [条, 指令.返回(无槽位)];
    return 函数;
}

中间模块 包装语义模块(中间函数[] 函数表)
{
    中间模块 模块;
    模块.入口函数键 = "__入口";
    函数表 ~= 构造空入口();
    模块.函数表 = 函数表;
    return 模块;
}

version (Windows)
{
    alias 一元机器调用 = extern(C) ulong function(ulong);
    alias 二元机器调用 = extern(C) ulong function(ulong, ulong);

    struct 可执行映像
    {
        void* 主体;
        ubyte* 字节;
        size_t 长度;
        void*[] 跳板;
    }

    可执行映像 装载可执行(const ref 映像材料 材料)
    {
        可执行映像 映;
        映.长度 = 材料.代码.length + 16;
        映.主体 = VirtualAlloc(null, 映.长度, MEM_COMMIT | MEM_RESERVE,
            PAGE_EXECUTE_READWRITE);
        if (映.主体 is null)
            throw new Exception("测试：VirtualAlloc 装载代码失败。");
        映.字节 = cast(ubyte*) 映.主体;
        映.字节[0 .. 材料.代码.length] = 材料.代码[];
        return 映;
    }

    void 释放可执行(ref 可执行映像 映)
    {
        if (映.主体 !is null)
            VirtualFree(映.主体, 0, MEM_RELEASE);
        foreach (板; 映.跳板)
            if (板 !is null)
                VirtualFree(板, 0, MEM_RELEASE);
        映 = 可执行映像.init;
    }

    ulong 材料函数偏移(const ref 映像材料 材料, string 名)
    {
        foreach (项; 材料.函数表)
            if (项.名称 == 名)
                return 项.偏移;
        throw new Exception("测试：材料函数表缺少“" ~ 名 ~ "”。");
    }

    /// 生成 C ABI 到内部原始 ABI 的跳板，并保存/恢复 Win64 非易失的 rdi、rsi。
    void* 造机器跳板(ref 可执行映像 映, ulong 函数偏移, uint 参数数)
    {
        编码器 跳;
        跳.加字节(0x57); // push rdi
        跳.加字节(0x56); // push rsi
        跳.减栈(8);
        if (参数数 >= 1)
            跳.复制寄存器(寄存器.rdi, 寄存器.rcx);
        if (参数数 >= 2)
            跳.复制寄存器(寄存器.rsi, 寄存器.rdx);
        跳.移动立即数(寄存器.rax, cast(ulong) 映.主体 + 函数偏移);
        跳.加字节(0xFF);
        跳.加字节(0xD0); // call rax
        跳.加栈(8);
        跳.加字节(0x5E); // pop rsi
        跳.加字节(0x5F); // pop rdi
        跳.加字节(0xC3);
        void* 板 = VirtualAlloc(null, 跳.代码.length, MEM_COMMIT | MEM_RESERVE,
            PAGE_EXECUTE_READWRITE);
        if (板 is null)
            throw new Exception("测试：VirtualAlloc 生成跳板失败。");
        auto 字节 = cast(ubyte*) 板;
        字节[0 .. 跳.代码.length] = 跳.代码[];
        映.跳板 ~= 板;
        return 板;
    }

    一元机器调用 取一元机器(const ref 映像材料 材料, ref 可执行映像 映, string 名)
    {
        const ulong 偏移 = 材料函数偏移(材料, 名);
        return cast(一元机器调用) 造机器跳板(映, 偏移, 1);
    }

    二元机器调用 取二元机器(const ref 映像材料 材料, ref 可执行映像 映, string 名)
    {
        const ulong 偏移 = 材料函数偏移(材料, 名);
        return cast(二元机器调用) 造机器跳板(映, 偏移, 2);
    }
}

void 断言单指令(槽位信息[] 槽表, 指令 条, string 期望, string 说明,
    系统类型 系统 = 系统类型.windows, 格式类型 格式 = 格式类型.PE32Plus)
{
    auto 材料 = 单指令材料(槽表, 条, 系统, 格式);
    const 段 = 取函数代码(材料, 0);
    size_t 值数 = 0;
    foreach (信息; 槽表)
        if (信息.类别 == 槽位类别.值)
            值数++;
    // 固定序言 31 字节，随后 xor eax,eax 2 字节，每个值槽清零 14 字节。
    const size_t 起点 = 33 + 14 * 值数;
    断言字节段(段, 起点, 期望, 说明);
}
bool 文本包含(const ref 映像材料 材料, string 内容)
{
    foreach (文本; 材料.文本表)
        if (文本.内容 == 内容)
            return true;
    return false;
}

ulong 材料函数索引(const ref 映像材料 材料, string 函数键)
{
    foreach (i, 项; 材料.函数表)
        if (项.名称 == 函数键)
            return i;
    return ulong.max;
}

int 区间诊断调用数(const ref 映像材料 材料, string 函数键, const(ulong)[] 诊断索引)
{
    const ulong 索引 = 材料函数索引(材料, 函数键);
    if (索引 == ulong.max)
        return -1;
    const ulong 起点 = 材料.函数表[cast(size_t) 索引].偏移;
    const ulong 终点 = 索引 + 1 < 材料.函数表.length
        ? 材料.函数表[cast(size_t)(索引 + 1)].偏移 : 材料.代码.length;
    int 数量 = 0;
    foreach (修正; 材料.修正表)
    {
        if (修正.区域 != 所在区域.代码 ||
            修正.类型 != 修正类型.PC相对32位地址 ||
            修正.目标 != 目标种类.函数)
            continue;
        if (修正.偏移 < 起点 || 修正.偏移 >= 终点)
            continue;
        foreach (目标; 诊断索引)
        {
            if (修正.索引 == 目标)
            {
                数量++;
                break;
            }
        }
    }
    return 数量;
}

中间函数 造原始空函数(string 键, string 显示名, size_t 参数数 = 0)
{
    中间函数 函数;
    函数.函数键 = 键;
    函数.显示名 = 显示名;
    函数.模式 = 函数模式.原始;
    foreach (i; 0 .. 参数数)
    {
        槽位信息 信息 = 字槽(cast(uint) i);
        信息.是参数 = true;
        函数.槽位表 ~= 信息;
        函数.参数槽位 ~= cast(uint) i;
    }
    函数.指令表 = [指令.返回(无槽位)];
    return 函数;
}
ulong 浮点位(double 值)
{
    return 双精度位模式(值);
}

bool 浮点同结果(ulong 得, ulong 期)
{
    const double 得数 = 位模式双精度(得);
    const double 期数 = 位模式双精度(期);
    if (isNaN(期数))
        return isNaN(得数);
    if (isInfinity(期数))
        return isInfinity(得数) && ((得 >> 63) == (期 >> 63));
    if (期数 == 0)
        return 得数 == 0 && ((得 >> 63) == (期 >> 63));
    return 得 == 期;
}

ulong 浮点排序位(ulong 位)
{
    return (位 & 0x8000_0000_0000_0000UL)
        ? ~位 : (位 | 0x8000_0000_0000_0000UL);
}

bool 浮点近结果(ulong 得, ulong 期, ulong 最大位差)
{
    const double 得数 = 位模式双精度(得);
    const double 期数 = 位模式双精度(期);
    if (isNaN(期数))
        return isNaN(得数);
    if (isInfinity(期数))
        return isInfinity(得数) && ((得 >> 63) == (期 >> 63));
    if (期数 == 0)
        return 得数 == 0 && ((得 >> 63) == (期 >> 63));
    const 甲序 = 浮点排序位(得);
    const 乙序 = 浮点排序位(期);
    const 差 = 甲序 > 乙序 ? 甲序 - 乙序 : 乙序 - 甲序;
    return 差 <= 最大位差;
}
中间模块 造大帧静态模块(size_t 槽数)
{
    中间模块 模块;
    模块.入口函数键 = "__入口";
    中间函数 大函数;
    大函数.函数键 = "大帧函数";
    大函数.显示名 = "大帧函数";
    大函数.模式 = 函数模式.原始;
    foreach (i; 0 .. 槽数)
        大函数.槽位表 ~= 字槽(cast(uint) i);
    const uint 末槽 = cast(uint)(槽数 - 1);
    大函数.返回槽位 = 末槽;
    大函数.指令表 = [指令.立即数(末槽, 1), 指令.返回(末槽)];
    模块.函数表 = [大函数, 构造空入口()];
    return 模块;
}
string 测试目录()
{
    const string 目录 = 临时.length > 0 ? 临时
        : buildPath("构建", "x86测试临时");
    if (!exists(目录))
        mkdirRecurse(目录);
    return 目录;
}

version (Windows)
{
    int 运行生成PE(ref 中间模块 模块, string 名称, int 期望, string 说明)
    {
        auto 材料 = 生成测试映像(模块, 系统类型.windows, 格式类型.PE32Plus);
        auto 字节 = 写出PE(材料);
        auto 检查 = 校验PE(字节);
        断言(检查.通过(), 说明 ~ "：PE 校验失败");
        if (!检查.通过())
            return -1;
        const 路径 = buildPath(测试目录(), 名称 ~ ".exe");
        write(路径, 字节);
        scope(exit)
            if (exists(路径))
                remove(路径);
        auto 结果 = execute([路径], null, Config.none);
        断言(结果.status == 期望,
            说明 ~ format("：退出码 %s，期望 %s", 结果.status, 期望));
        return 结果.status;
    }
}

外部函数声明 造退出声明(标量类型 参数类型 = 标量类型.整数)
{
    外部函数声明 声明;
    声明.函数键 = "退出";
    声明.符号名 = "kernel32.dll!ExitProcess";
    声明.参数类型 = [参数类型];
    声明.返回类型 = 标量类型.空;
    return 声明;
}

size_t 统计导入槽修正(const ref 映像材料 材料, ulong 导入索引)
{
    size_t 数量 = 0;
    foreach (修正; 材料.修正表)
    {
        if (修正.区域 == 所在区域.代码 &&
            修正.类型 == 修正类型.导入槽相对32位 &&
            修正.目标 == 目标种类.导入槽 && 修正.索引 == 导入索引)
            数量++;
    }
    return 数量;
}

bool 有刷新字段修正(const ref 映像材料 材料, size_t 函数索引,
    size_t 序列起点, ulong 导入索引)
{
    const ulong 字段偏移 = 材料.函数表[函数索引].偏移 + cast(ulong) 序列起点 + 40;
    foreach (修正; 材料.修正表)
    {
        if (修正.区域 == 所在区域.代码 &&
            修正.类型 == 修正类型.导入槽相对32位 &&
            修正.目标 == 目标种类.导入槽 && 修正.索引 == 导入索引 &&
            修正.偏移 == 字段偏移)
            return true;
    }
    return false;
}
