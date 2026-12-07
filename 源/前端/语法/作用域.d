module 前端.语法.作用域;

import 基础.诊断 : 语法错误;
import 前端.语义.符号表 : 符号种类;

/// 词法作用域与变量、参数、循环变量的符号登记。
mixin template 作用域管理()
{
    protected void 入域()
    {
        int[string] 域;
        变量域 ~= 域;
    }

    protected void 出域()
    {
        变量域 = 变量域[0 .. $ - 1];
    }

    protected int 查变量符号(string 名)
    {
        foreach_reverse (域; 变量域)
            if (名 in 域)
                return 域[名];
        return 0;
    }

    protected int 声明变量(string 名, string 类型, int 行, int 列,
        符号种类 种类 = 符号种类.局部变量)
    {
        if (变量域.length == 0)
            语法错误(行, 列, "内部错误：缺少作用域。", "Y0001");
        if (名 in 变量域[$ - 1])
            语法错误(行, 列, "名称“" ~ 名 ~ "”在同一作用域内重复声明。", "Y3002");
        if (是用户函数(名))
            语法错误(行, 列, "名称“" ~ 名 ~ "”与已定义的函数同名。", "Y3002");
        auto 实际种类 = 种类;
        if (种类 == 符号种类.局部变量 && 变量域.length == 1)
            实际种类 = 符号种类.全局变量;
        auto 编号 = 上下文.符号.添加变量(名, 类型, 实际种类, 行, 列);
        变量域[$ - 1][名] = 编号;
        词法.登记名(名);
        return 编号;
    }

    /// 函数参数在符号表中保留“参数”种类，区别于普通局部变量。
    protected int 声明参数(string 名, string 类型, int 行, int 列)
    {
        return 声明变量(名, 类型, 行, 列, 符号种类.参数);
    }

    /// 循环变量在符号表中保留“循环变量”种类。
    protected int 声明循环变量(string 名, string 类型, int 行, int 列)
    {
        return 声明变量(名, 类型, 行, 列, 符号种类.循环变量);
    }
}
