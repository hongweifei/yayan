module 前端.语法.表达式;

import 公共.诊断;

import std.algorithm.searching : canFind;
import std.array : join;
import std.string : split;

import 前端.词法.词法单元;
import 前端.词法.标点 : 左分组标, 右分组标;
import 前端.语言.配置 : 语言配置, 语法风格;
import 前端.语法.分析基础;
import 前端.编译状态;
import 前端.语义.符号表 : 记录定义, 映射定义, 枚举定义, 细化定义;
import 语言.语法树;
import 语言.内置;
import 语言.类型 : 映射类型, 枚举类型;
import 前端.语法.表达式实现.逻辑比较;
import 前端.语法.表达式实现.位算算术;
import 前端.语法.表达式实现.后缀;
import 前端.语法.表达式实现.基本字面;
import 前端.语法.表达式实现.类型字面与调用;

/// 表达式分析：或、且、比较、加减、乘除、幂、一元、后缀与基本表达式。
class 表达式分析器 : 分析基础
{
    /// 日文比较的右操作数只读到比较词之前，避免把“零より大きい”读成连环比较。
    protected bool 停止比较;
    /// 计数循环读取终点时，不能把“的每一个”读成属性调用。
    protected bool 停止后缀;
    /// 条件表达式不允许类型引导字面量，避免把“如果甲：”里的变量读成类型名。
    protected bool 禁止类型头;
    /// 声明或赋值的目标类型已知时，类型引导字面量可以省去类型名。
    private string 期望类型;

    this(string 文本, string 文件, 编译上下文 上下文, string[] 导入链,
        string 命名空间 = "", 语言配置 语言 = 语言配置.init)
    {
        super(文本, 文件, 上下文, 导入链, 命名空间, 语言);
    }

    protected 节点 分析表达式()
    {
        return 分析或();
    }

    mixin 逻辑比较!();
    mixin 位算算术!();
    mixin 后缀!();
    mixin 基本字面!();
    mixin 类型字面与调用!();
}
