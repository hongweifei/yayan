module 后端.C.后端;

import 后端.接口 : 代码后端;
import 后端.C.生成器 : C生成器;
import 后端.C.运行库 : 运行库源;
import 前端.语法.语法树 : 节点;

/// C 后端：组合 C 生成器与内嵌运行库。
class C后端 : 代码后端
{
    private C生成器 生成器;

    this(bool 生成行映射 = false)
    {
        生成器 = new C生成器(生成行映射);
    }

    string 生成(ref 节点 程序)
    {
        return 生成器.生成(程序, 运行库源);
    }
}
