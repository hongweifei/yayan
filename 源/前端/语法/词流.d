module 前端.语法.词流;

import 基础.诊断 : 语法错误;
import 前端.词法.词法单元 : 词, 词类;

/// 语法分析的词流读取与语句边界判断。
mixin template 词流状态()
{
    protected 词 看(int k = 0)
    {
        while (缓冲.length <= k)
            缓冲 ~= 词法.取词();
        return 缓冲[k];
    }

    protected 词 取()
    {
        auto w = 看(0);
        缓冲 = 缓冲[1 .. $];
        return w;
    }

    /// 回退到某个词的起点，用于顶层在读取名称后判断句式。
    protected void 复位到(词 w)
    {
        缓冲.length = 0;
        词法.复位(w.起, w.行, w.列);
    }

    protected bool 遇(string 键)
    {
        auto w = 看();
        return w.类 == 词类.关键字 && w.键 == 键;
    }

    protected bool 遇标(string 文)
    {
        auto w = 看();
        return w.类 == 词类.标点 && w.文 == 文;
    }

    protected bool 遇结束()
    {
        return 看().类 == 词类.结束;
    }

    protected void 期待(string 键, string 消息)
    {
        if (!遇(键))
            语法错误(看().行, 看().列, 消息);
        取();
    }

    protected void 期待标(string 文, string 消息)
    {
        if (!遇标(文))
            语法错误(看().行, 看().列, 消息);
        取();
    }

    /// 判断一个词是否直接结束句子。逗号还取决于后面的词。
    protected bool 是句末(词 w)
    {
        return w.类 == 词类.标点 &&
            (w.文 == "。" || w.文 == "？" || w.文 == "！" || w.文 == "；");
    }

    /// 判断一个词是否关闭当前语句组。
    protected bool 是组末(词 w)
    {
        return w.类 == 词类.标点 &&
            (w.文 == "。" || w.文 == "？" || w.文 == "！");
    }

    /// 结束一个语句。句号、问号、叹号与分号都可以结束当前语句；
    /// 逗号在后续词开始一条语句时作为同组语句的分隔。
    protected 词 结束句()
    {
        if (是句末(看()))
        {
            auto w = 取();
            上一结束符 = w.文;
            return w;
        }
        if (遇标("，") && (是语句开头(看(1)) || 是连接词起句(看(1), 看(2))))
        {
            auto w = 取();
            上一结束符 = w.文;
            return w;
        }
        语法错误(看().行, 看().列, "语句应以“。”“？”“！”或“；”结束。");
        return 词.init;
    }

    protected bool 是语句开头(词 w)
    {
        if (w.类 != 词类.关键字)
            return false;
        switch (w.键)
        {
            case "否则":
            case "设":
            case "令":
            case "输出":
            case "如果":
            case "当":
            case "对":
            case "对于":
            case "将":
            case "判断":
            case "返回":
            case "跳出":
            case "继续":
                return true;
            default:
                return false;
        }
    }

    /// 判断两个相邻词是否构成语句开头的篇章连接词。
    protected bool 是连接词起句(词 首, 词 次)
    {
        return 首.类 == 词类.标识 && 词法.是连接词(首.文) &&
               次.类 == 词类.标点 && 次.文 == "，";
    }

    /// 跳过语句开头的篇章连接词。连接词后必须紧跟逗号，
    /// 它只影响阅读，不进入语法树。
    protected void 跳过连接词()
    {
        while (看().类 == 词类.标识 && 词法.是连接词(看().文) &&
               是连接词起句(看(), 看(1)))
        {
            取();
            取();
        }
    }

    /// 判断名称之后是否紧跟“（类型）”形式的类型标注。调用前词法缓冲区应为空。
    protected bool 有括号类型标注()
    {
        if (缓冲.length != 0)
            语法错误(缓冲[0].行, 缓冲[0].列, "内部错误：读取类型标注前有多余的预读词。");
        return 词法.有括号类型标注();
    }

    /// 读取“（类型）”形式的类型标注。调用前应确认名称之后紧跟左圆括号。
    protected string 读括号类型标注()
    {
        if (缓冲.length != 0)
            语法错误(缓冲[0].行, 缓冲[0].列, "内部错误：读取类型标注前有多余的预读词。");
        return 词法.读取括号类型标注();
    }

    /// 读取名称。若当前已有预读词，先回退到它的起点。
    protected string 取名称(string[] 终止, bool 止于数字 = false)
    {
        if (缓冲.length > 0)
        {
            auto w = 缓冲[0];
            缓冲.length = 0;
            词法.复位(w.起, w.行, w.列);
        }
        return 词法.读取名称(终止, 止于数字);
    }
}
