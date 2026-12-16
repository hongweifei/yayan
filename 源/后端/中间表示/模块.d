module 后端.中间表示.模块;

import 后端.中间表示.基础;
import 后端.中间表示.指令;

/// 顶层程序入口值函数的稳定键。
immutable string 入口函数键 = "__入口";

enum 函数模式 : ubyte
{
    原始,
    值
}

struct 槽位信息
{
    uint 编号;
    槽位类别 类别;
    string 名称;
    string 类型;
    bool 是参数;
    bool 是返回;
}

struct 尾调用线索
{
    /// 尾位置调用指令在函数指令表中的下标。
    uint 指令位置;
    string 目标函数键;
    bool 自尾调用;
}

struct 中间函数
{
    string 函数键;
    string 显示名;
    string 命名空间;
    函数模式 模式;
    槽位号[] 参数槽位;
    /// 值函数为返回装箱值的值槽位；原始函数无返回值时为无槽位。
    槽位号 返回槽位 = 无槽位;
    string 返回类型;
    string[] 参数类型;
    /// 栈帧槽位表。槽位编号就是本数组下标，字槽位与值槽位统一编号。
    槽位信息[] 槽位表;
    指令[] 指令表;
    尾调用线索[] 尾调用线索表;
    int 行;
    int 列;
    string 文件;
}

struct 外部函数声明
{
    string 函数键;
    string 符号名;
    /// 语言标量类型名（数值/整数/长整数/地址/字节/真伪/空），供架构后端按目标 C ABI 映射。
    string[] 参数类型;
    string 返回类型;
    /// 符号名为 "__syscall" 时调用降级为“系统调用”指令，不按普通 C ABI 调用；
    /// 调用时第一个实参为系统调用编号，其余实参为系统调用参数。
    bool 是系统调用;
    int 行;
    int 列;
    string 文件;
}

struct 全局变量
{
    string 名称;
    string 类型;
    ulong 大小;
    /// 值函数的全局变量是 16 字节装箱值；原始函数的是 8 字节机器字。
    bool 是值变量;
    bool 有初值;
    /// 能静态确定的字面量初值，供映像材料与调试查看；入口函数仍按语句顺序赋值。
    值标签 初值标签 = 值标签.空;
    ulong 初值字;
    uint 辅助字;
    uint 初值文本索引 = 无槽位;
    int 行;
    int 列;
    string 文件;
}

struct 文本常量
{
    /// UTF-8 字节，不含结尾零字节；后端材料化时追加结尾零字节。
    ubyte[] 字节;
}

struct 中间模块
{
    string 名称;
    string 源文件;
    中间函数[] 函数表;
    外部函数声明[] 外部函数声明表;
    全局变量[] 全局变量表;
    文本常量[] 文本常量表;
    /// 默认空；生成入口时由降级器填写，合并模块时保留首个非空值。
    string 入口函数键 = "";
}

/// 登记文本常量，重复内容复用同一下标。
uint 添加文本常量(ref 中间模块 模块, string 内容)
{
    foreach (i, 常量; 模块.文本常量表)
    {
        if (cast(string) 常量.字节 == 内容)
            return cast(uint) i;
    }
    auto 下标 = cast(uint) 模块.文本常量表.length;
    文本常量 常量;
    常量.字节 = cast(ubyte[]) 内容.dup;
    模块.文本常量表 ~= 常量;
    return 下标;
}

int 查找函数索引(const ref 中间模块 模块, string 函数键)
{
    foreach (i, 函数; 模块.函数表)
    {
        if (函数.函数键 == 函数键)
            return cast(int) i;
    }
    return -1;
}

int 查找外部函数索引(const ref 中间模块 模块, string 函数键)
{
    foreach (i, 声明; 模块.外部函数声明表)
    {
        if (声明.函数键 == 函数键)
            return cast(int) i;
    }
    return -1;
}

int 查找全局索引(const ref 中间模块 模块, string 名称)
{
    foreach (i, 变量; 模块.全局变量表)
    {
        if (变量.名称 == 名称)
            return cast(int) i;
    }
    return -1;
}
