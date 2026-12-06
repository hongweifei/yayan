module 前端.语法.语法树;

import std.array : appender, Appender;
import std.format : format;

/// 语法树的节点类别。所有表层变式最终都归一到这些类别。
enum 节点类 : ubyte
{
    程序,
    语句组,
    声明,
    赋值,
    输出,
    条件,
    当循环,
    计数循环,
    遍历循环,
    函数定义,
    返回,
    跳出,
    继续,
    注释,
    表达式语句,
    字面数,
    字面文,
    字面真伪,
    字面空,
    名称,
    一元,
    二元,
    调用,
    表字面
}

string 类名(节点类 类)
{
    switch (类)
    {
        case 节点类.程序: return "程序";
        case 节点类.语句组: return "语句组";
        case 节点类.声明: return "声明";
        case 节点类.赋值: return "赋值";
        case 节点类.输出: return "输出";
        case 节点类.条件: return "条件";
        case 节点类.当循环: return "当循环";
        case 节点类.计数循环: return "计数循环";
        case 节点类.遍历循环: return "遍历循环";
        case 节点类.函数定义: return "函数定义";
        case 节点类.返回: return "返回";
        case 节点类.跳出: return "跳出";
        case 节点类.继续: return "继续";
        case 节点类.注释: return "注释";
        case 节点类.表达式语句: return "表达式语句";
        case 节点类.字面数: return "字面数";
        case 节点类.字面文: return "字面文";
        case 节点类.字面真伪: return "字面真伪";
        case 节点类.字面空: return "字面空";
        case 节点类.名称: return "名称";
        case 节点类.一元: return "一元";
        case 节点类.二元: return "二元";
        case 节点类.调用: return "调用";
        case 节点类.表字面: return "表字面";
        default: return "未知";
    }
}

struct 节点
{
    节点类 类;
    string 名;
    string 命名空间;
    string 函数键;
    string[] 名表;
    string[] 类型表;
    string 类型;
    double 数;
    string 文;
    bool 布尔;
    节点[] 子;
    int 行;
    int 列;

    static 节点 造(节点类 类, int 行 = 0, int 列 = 0)
    {
        节点 n;
        n.类 = 类;
        n.行 = 行;
        n.列 = 列;
        return n;
    }
}

节点 数节点(double 值, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.字面数, 行, 列);
    n.数 = 值;
    return n;
}

节点 文节点(string 值, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.字面文, 行, 列);
    n.文 = 值;
    return n;
}

节点 真伪节点(bool 值, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.字面真伪, 行, 列);
    n.布尔 = 值;
    return n;
}

节点 空节点(int 行 = 0, int 列 = 0)
{
    return 节点.造(节点类.字面空, 行, 列);
}

节点 名节点(string 名, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.名称, 行, 列);
    n.名 = 名;
    return n;
}

节点 一元节点(string 运算, 节点 操作数, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.一元, 行, 列);
    n.名 = 运算;
    n.子 ~= 操作数;
    return n;
}

节点 二元节点(string 运算, 节点 左, 节点 右, int 行 = 0, int 列 = 0)
{
    auto n = 节点.造(节点类.二元, 行, 列);
    n.名 = 运算;
    n.子 ~= 左;
    n.子 ~= 右;
    return n;
}

节点 调用节点(string 名, 节点[] 实参, int 行 = 0, int 列 = 0, string 函数键 = "")
{
    auto n = 节点.造(节点类.调用, 行, 列);
    n.名 = 名;
    n.函数键 = 函数键;
    n.子 = 实参;
    return n;
}

节点 语句组节点()
{
    return 节点.造(节点类.语句组);
}

private void 写字符串(ref Appender!string b, string s)
{
    b.put("\"");
    foreach (ubyte c; cast(const(ubyte)[]) s)
    {
        switch (c)
        {
            case '"': b.put("\\\""); break;
            case '\\': b.put("\\\\"); break;
            case '\n': b.put("\\n"); break;
            case '\r': b.put("\\r"); break;
            case '\t': b.put("\\t"); break;
            default:
                if (c < 0x20)
                    b.put(format("\\u%04x", c));
                else
                    b.put(cast(char) c);
        }
    }
    b.put("\"");
}

private void 字段名(ref Appender!string b, ref bool 首, string 名)
{
    if (!首)
        b.put(",");
    首 = false;
    b.put("\"");
    b.put(名);
    b.put("\":");
}

private void 写节点(ref Appender!string b, const ref 节点 n)
{
    b.put("{");
    bool 首 = true;

    字段名(b, 首, "类别");
    写字符串(b, 类名(n.类));

    final switch (n.类)
    {
        case 节点类.程序:
        case 节点类.语句组:
            字段名(b, 首, "子");
            b.put("[");
            foreach (i, c; n.子)
            {
                if (i) b.put(",");
                写节点(b, c);
            }
            b.put("]");
            break;

        case 节点类.声明:
            字段名(b, 首, "名称");
            写字符串(b, n.名);
            if (n.类型.length > 0)
            {
                字段名(b, 首, "类型");
                写字符串(b, n.类型);
            }
            if (n.子.length > 0)
            {
                字段名(b, 首, "初值");
                写节点(b, n.子[0]);
            }
            break;

        case 节点类.赋值:
            字段名(b, 首, "名称");
            写字符串(b, n.名);
            字段名(b, 首, "值");
            写节点(b, n.子[0]);
            break;

        case 节点类.输出:
            字段名(b, 首, "参数");
            b.put("[");
            foreach (i, c; n.子)
            {
                if (i) b.put(",");
                写节点(b, c);
            }
            b.put("]");
            break;

        case 节点类.条件:
            字段名(b, 首, "条件");
            写节点(b, n.子[0]);
            字段名(b, 首, "成立");
            写节点(b, n.子[1]);
            if (n.子.length > 2)
            {
                字段名(b, 首, "否则");
                写节点(b, n.子[2]);
            }
            break;

        case 节点类.当循环:
            字段名(b, 首, "条件");
            写节点(b, n.子[0]);
            字段名(b, 首, "循环体");
            写节点(b, n.子[1]);
            break;

        case 节点类.计数循环:
            字段名(b, 首, "变量");
            写字符串(b, n.名);
            字段名(b, 首, "起");
            写节点(b, n.子[0]);
            字段名(b, 首, "止");
            写节点(b, n.子[1]);
            字段名(b, 首, "循环体");
            写节点(b, n.子[2]);
            break;

        case 节点类.遍历循环:
            字段名(b, 首, "变量");
            写字符串(b, n.名);
            字段名(b, 首, "表");
            写节点(b, n.子[0]);
            字段名(b, 首, "循环体");
            写节点(b, n.子[1]);
            break;

        case 节点类.函数定义:
            字段名(b, 首, "名称");
            写字符串(b, n.名);
            字段名(b, 首, "参数");
            b.put("[");
            foreach (i, p; n.名表)
            {
                if (i) b.put(",");
                写字符串(b, p);
            }
            b.put("]");
            bool 有参数类型 = false;
            foreach (类型; n.类型表)
            {
                if (类型.length > 0)
                {
                    有参数类型 = true;
                    break;
                }
            }
            if (有参数类型)
            {
                字段名(b, 首, "参数类型");
                b.put("[");
                foreach (i, p; n.名表)
                {
                    if (i) b.put(",");
                    string 类型 = i < n.类型表.length && n.类型表[i].length > 0 ? n.类型表[i] : "任意";
                    写字符串(b, 类型);
                }
                b.put("]");
            }
            字段名(b, 首, "函数体");
            写节点(b, n.子[0]);
            break;

        case 节点类.返回:
            字段名(b, 首, "值");
            写节点(b, n.子[0]);
            break;

        case 节点类.跳出:
        case 节点类.继续:
            break;

        case 节点类.注释:
            字段名(b, 首, "文");
            写字符串(b, n.文);
            break;

        case 节点类.表达式语句:
            字段名(b, 首, "表达式");
            写节点(b, n.子[0]);
            break;

        case 节点类.字面数:
            字段名(b, 首, "值");
            b.put(format("%.17g", n.数));
            break;

        case 节点类.字面文:
            字段名(b, 首, "值");
            写字符串(b, n.文);
            break;

        case 节点类.字面真伪:
            字段名(b, 首, "值");
            b.put(n.布尔 ? "true" : "false");
            break;

        case 节点类.字面空:
            break;

        case 节点类.名称:
            字段名(b, 首, "名称");
            写字符串(b, n.名);
            break;

        case 节点类.一元:
            字段名(b, 首, "运算");
            写字符串(b, n.名);
            字段名(b, 首, "操作数");
            写节点(b, n.子[0]);
            break;

        case 节点类.二元:
            字段名(b, 首, "运算");
            写字符串(b, n.名);
            字段名(b, 首, "左");
            写节点(b, n.子[0]);
            字段名(b, 首, "右");
            写节点(b, n.子[1]);
            break;

        case 节点类.调用:
            字段名(b, 首, "名称");
            写字符串(b, n.名);
            字段名(b, 首, "实参");
            b.put("[");
            foreach (i, c; n.子)
            {
                if (i) b.put(",");
                写节点(b, c);
            }
            b.put("]");
            break;

        case 节点类.表字面:
            字段名(b, 首, "元素");
            b.put("[");
            foreach (i, c; n.子)
            {
                if (i) b.put(",");
                写节点(b, c);
            }
            b.put("]");
            break;
    }

    b.put("}");
}

/// 输出规范化的语法树 JSON。四种变式的同一程序应得到完全相同的文本。
string 转JSON(const ref 节点 根)
{
    auto 缓冲 = appender!string;
    写节点(缓冲, 根);
    return 缓冲.data;
}
