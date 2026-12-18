module 前端.语法.语法树JSON;

import std.array : appender, Appender;
import std.format : format;

import 公共.版本 : 版本号;
import 公共.JSON : 写JSON字符串;
import 语言.节点访问者 : 节点访问者, 接受;
import 语言.语法树;
import 语言.类型 : 规范类型名;

/// 语法树 JSON 文档信封的格式标识与当前版本。
immutable string 语法树JSON格式 = "雅言语法树";
immutable string 语法树JSON版本 = 版本号;

private void 字段名(ref Appender!string b, ref bool 首, string 名)
{
    if (!首)
        b.put(",");
    首 = false;
    b.put("\"");
    b.put(名);
    b.put("\":");
}

/// 语法树 JSON 访问者。每个节点处理方法只写自己的字段，
/// 子节点统一通过“接受”继续分派。
private class JSON序列化器 : 节点访问者
{
    Appender!string 缓冲;

    this()
    {
        缓冲 = appender!string;
    }

    void 写头部(ref 节点 n, out bool 首)
    {
        缓冲.put("{");
        首 = true;
        字段名(缓冲, 首, "类别");
        写JSON字符串(缓冲, 类名(n.类));
    }

    void 写子(ref 节点[] 子)
    {
        缓冲.put("[");
        foreach (i, ref c; 子)
        {
            if (i)
                缓冲.put(",");
            接受(c, this);
        }
        缓冲.put("]");
    }

    void 写字段(ref bool 首, string 名)
    {
        字段名(缓冲, 首, 名);
    }

    void 访问程序(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "子");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问语句组(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "子");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问声明(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        if (n.类型.length > 0)
        {
            写字段(首, "类型");
            写JSON字符串(缓冲, n.类型);
        }
        if (n.子.length > 0)
        {
            写字段(首, "初值");
            接受(n.子[0], this);
        }
        缓冲.put("}");
    }

    void 访问赋值(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "值");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问输出(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "参数");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问条件(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "条件");
        接受(n.子[0], this);
        写字段(首, "成立");
        接受(n.子[1], this);
        if (n.子.length > 2)
        {
            写字段(首, "否则");
            接受(n.子[2], this);
        }
        缓冲.put("}");
    }

    void 访问当循环(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "条件");
        接受(n.子[0], this);
        写字段(首, "循环体");
        接受(n.子[1], this);
        缓冲.put("}");
    }

    void 访问计数循环(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "变量");
        写JSON字符串(缓冲, n.名);
        写字段(首, "起");
        接受(n.子[0], this);
        写字段(首, "止");
        接受(n.子[1], this);
        写字段(首, "循环体");
        接受(n.子[2], this);
        缓冲.put("}");
    }

    void 访问遍历循环(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "变量");
        写JSON字符串(缓冲, n.名);
        写字段(首, "表");
        接受(n.子[0], this);
        写字段(首, "循环体");
        接受(n.子[1], this);
        缓冲.put("}");
    }

    void 访问函数定义(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "参数");
        缓冲.put("[");
        foreach (i, p; n.名表)
        {
            if (i)
                缓冲.put(",");
            写JSON字符串(缓冲, p);
        }
        缓冲.put("]");

        bool 有参数类型 = false;
        foreach (类型; n.类型表)
        {
            if (类型.length > 0)
            {
                有参数类型 = true;
                break;
            }
        }
        if (n.可失败)
        {
            写字段(首, "可能失败");
            缓冲.put("true");
        }
        if (n.公开)
        {
            写字段(首, "公开");
            缓冲.put("true");
        }

        if (有参数类型)
        {
            写字段(首, "参数类型");
            缓冲.put("[");
            foreach (i, p; n.名表)
            {
                if (i)
                    缓冲.put(",");
                string 类型 = i < n.类型表.length && n.类型表[i].length > 0 ? n.类型表[i] : "任意";
                写JSON字符串(缓冲, 类型);
            }
            缓冲.put("]");
        }

        写字段(首, "函数体");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问返回(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "值");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问跳出(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        缓冲.put("}");
    }

    void 访问继续(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        缓冲.put("}");
    }

    void 访问注释(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "文");
        写JSON字符串(缓冲, n.文);
        缓冲.put("}");
    }

    void 访问表达式语句(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "表达式");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问字面数(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "值");
        缓冲.put(format("%.17g", n.数));
        缓冲.put("}");
    }

    void 访问字面文(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "值");
        写JSON字符串(缓冲, n.文);
        缓冲.put("}");
    }

    void 访问字面真伪(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "值");
        缓冲.put(n.布尔 ? "true" : "false");
        缓冲.put("}");
    }

    void 访问字面空(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        缓冲.put("}");
    }

    void 访问名称(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        缓冲.put("}");
    }

    void 访问一元(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "运算");
        写JSON字符串(缓冲, n.名);
        写字段(首, "操作数");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问二元(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "运算");
        写JSON字符串(缓冲, n.名);
        写字段(首, "左");
        接受(n.子[0], this);
        写字段(首, "右");
        接受(n.子[1], this);
        缓冲.put("}");
    }

    void 访问调用(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "实参");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问表字面(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        if (n.类型 == "记录")
        {
            写字段(首, "记录");
            缓冲.put("true");
        }
        写字段(首, "元素");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问记录定义(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "字段");
        缓冲.put("[");
        foreach (i, 字段; n.名表)
        {
            if (i)
                缓冲.put(",");
            缓冲.put("{");
            bool 字段首 = true;
            字段名(缓冲, 字段首, "名称");
            写JSON字符串(缓冲, 字段);
            字段名(缓冲, 字段首, "类型");
            写JSON字符串(缓冲, n.类型表[i]);
            缓冲.put("}");
        }
        缓冲.put("]");
        缓冲.put("}");
    }

    void 访问映射定义(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "键类型");
        写JSON字符串(缓冲, n.类型表.length > 0 ? n.类型表[0] : "");
        写字段(首, "值类型");
        写JSON字符串(缓冲, n.类型表.length > 1 ? n.类型表[1] : "");
        缓冲.put("}");
    }

    void 访问枚举定义(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "案例");
        缓冲.put("[");
        foreach (i, 案例; n.名表)
        {
            if (i)
                缓冲.put(",");
            写JSON字符串(缓冲, 案例);
        }
        缓冲.put("]");
        bool 有载荷 = false;
        foreach (项; n.类型表)
        {
            if (项.length > 0)
                有载荷 = true;
        }
        if (有载荷)
        {
            写字段(首, "载荷");
            缓冲.put("[");
            foreach (i, 项; n.类型表)
            {
                if (i)
                    缓冲.put(",");
                写JSON字符串(缓冲, 项);
            }
            缓冲.put("]");
        }
        缓冲.put("}");
    }

    void 访问枚举字面(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "案例");
        写JSON字符串(缓冲, n.文);
        缓冲.put("}");
    }

    void 访问类型判断(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "运算");
        写JSON字符串(缓冲, n.名);
        写字段(首, "类型");
        写JSON字符串(缓冲, n.类型);
        写字段(首, "子");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问细化定义(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        写字段(首, "基础类型");
        写JSON字符串(缓冲, n.类型);
        写字段(首, "校验函数");
        写JSON字符串(缓冲, n.文);
        写字段(首, "编译时");
        缓冲.put(n.布尔 ? "true" : "false");
        缓冲.put("}");
    }

    void 访问细化校验(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "类型");
        写JSON字符串(缓冲, n.文);
        写字段(首, "子");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问常量声明(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        写JSON字符串(缓冲, n.名);
        if (n.类型.length > 0)
        {
            写字段(首, "类型");
            写JSON字符串(缓冲, 规范类型名(n.类型));
        }
        if (n.子.length > 0)
        {
            写字段(首, "初值");
            接受(n.子[0], this);
        }
        缓冲.put("}");
    }

    void 访问公开声明(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "名称");
        缓冲.put("[");
        foreach (i, 名; n.名表)
        {
            if (i)
                缓冲.put(",");
            写JSON字符串(缓冲, 名);
        }
        缓冲.put("]");
        缓冲.put("}");
    }

    void 访问模块初始化(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "函数体");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问尝试(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "尝试体");
        接受(n.子[0], this);
        if (n.有处理 && n.子.length > 1)
        {
            写字段(首, "出错");
            接受(n.子[1], this);
        }
        缓冲.put("}");
    }

    void 访问出错(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        if (n.有绑定 && n.名.length > 0)
        {
            写字段(首, "原因");
            写JSON字符串(缓冲, n.名);
        }
        写字段(首, "处理体");
        接受(n.子[0], this);
        缓冲.put("}");
    }

    void 访问报错(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        if (n.传播)
        {
            写字段(首, "传播");
            缓冲.put("true");
        }
        写字段(首, "参数");
        写子(n.子);
        缓冲.put("}");
    }

    void 访问离开时(ref 节点 n)
    {
        bool 首;
        写头部(n, 首);
        写字段(首, "清理");
        接受(n.子[0], this);
        缓冲.put("}");
    }
}

/// 输出规范化的语法树 JSON 文档信封。同一程序在各语言变式下应得到完全相同的文本。
/// 顶层固定写出格式标识、版本与根节点，根节点保留节点自身的字段序列化。
string 转JSON(ref 节点 根)
{
    auto 访问者 = new JSON序列化器;
    接受(根, 访问者);
    auto 文档 = appender!string;
    文档.put(`{"格式":`);
    写JSON字符串(文档, 语法树JSON格式);
    文档.put(`,"版本":`);
    写JSON字符串(文档, 语法树JSON版本);
    文档.put(`,"根":`);
    文档.put(访问者.缓冲.data);
    文档.put("}");
    return 文档.data;
}
