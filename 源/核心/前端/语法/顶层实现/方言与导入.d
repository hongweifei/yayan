module 前端.语法.顶层实现.方言与导入;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.file : exists, isDir, readText;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, dirSeparator;
import std.string : indexOf, split, strip;

import 公共.诊断;
import 前端.词法.词法单元;
import 前端.语言.配置 : 语法风格, 语言配置;
import 前端.语言.指令 : 解析语言指令;
import 前端.包边界 : 包归属;
import 前端.语法.参数 : 参数声明; // 方言顶层 mixin 的函数签名使用。
import 前端.编译状态;
import 前端.语法.语句;
import 语言.语法树;
import 前端.语法.模块导入 : 模块加载;
import 前端.语义.符号表 : 记录定义, 映射定义, 枚举定义, 细化定义;
import 语言.类型 : 是类型名, 是表类型, 表类型, 表元素类型, 带元素表类型, 记录类型, 映射类型, 枚举类型, 空类型, 真伪类型;
import 前端.语法.方言.中文顶层;
import 前端.语法.方言.英文顶层;
import 前端.语法.方言.日文顶层;
import 前端.语法.方言.顶层类型;

mixin template 方言与导入()
{
    /// 方言顶层入口：英文函数、日文函数与日文后置导入。
    /// 中文的导入与函数定义由规范中文顶层处理。
    protected bool 分析方言顶层()
    {
        final switch (语言.语法)
        {
            case 语法风格.中文:
                return false;
            case 语法风格.英文:
                if (遇("函数"))
                {
                    加入本地函数(分析英文函数());
                    return true;
                }
                return false;
            case 语法风格.日文:
                if (遇("関数"))
                {
                    加入本地函数(分析日文函数());
                    return true;
                }
                if (看().类 == 词类.标点 && 看().文 == "《")
                {
                    日文导入();
                    return true;
                }
                return false;
        }
    }

    private void 导入模块()
    {
        auto 引词 = 取();
        对齐词法();
        auto 名 = 词法.读取书名();
        string 别名 = 名;
        if (遇("为"))
        {
            取();
            对齐词法();
            别名 = 词法.读取名称([]);
            if (别名.canFind("·"))
                语法错误(引词.行, 引词.列, "模块别名不能包含“·”。");
        }
        if (遇标("。") || 遇标("；") || 遇标("？") || 遇标("！"))
            取();
        导入模块路径(名, 别名, 引词);
    }

    private void 加入本地函数(节点 f)
    {
        加入函数集(f);
        导出函数集 ~= f;
    }

    private void 加入函数集(节点 f)
    {
        auto 键 = f.函数键.length > 0 ? f.函数键 : f.名;
        if (键 in 函数已纳入)
            return;
        函数已纳入[键] = true;
        函数集 ~= f;
    }
}
