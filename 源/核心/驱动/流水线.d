module 驱动.流水线;

import std.file : exists, mkdirRecurse, write;
import std.path : dirName, setExtension, stripExtension;
import std.stdio;

import 公共.诊断 : 诊断错误, 诊断集合, 检查成功JSON, 检查失败JSON, 诊断JSON, 诊断列表JSON;
import 前端.分析;
import 前端.编译状态 : 包规则;
import 前端.语法.语法树JSON : 转JSON;
import 驱动.构建模式 : 构建模式;
import 驱动.命令行;
import 公共.目标模型 : 解析目标;
public import 驱动.查找路径 : 搜索路径;
import 驱动.原生编译 : 编译原生;
import 驱动.原生流水线 : 降级用户程序, 构建最终模块;
import 后端.中间表示.模块 : 中间模块;
import 后端.中间表示.转储 : 转储模块;

int 编译到(string 源文件, string 输出, string[] 模块路径,
    string[][string] 包搜索路径 = null, string 语言 = "中文",
    构建模式 模式 = 构建模式.标准, 包规则[string] 包规则表 = null,
    string 根包名 = "", string 目标名 = "宿主")
{
    return 编译原生(源文件, 输出, 模块路径, 包搜索路径, 语言, 模式,
        包规则表, 根包名, 目标名);
}

int 命令编译(string[] 参数)
{
    auto o = 解析选项(参数);
    auto 目标 = 解析目标(o.目标);
    auto 输出 = o.输出.length > 0 ? o.输出 : stripExtension(o.源文件) ~ 目标.后缀;
    return 编译到(o.源文件, 输出, 搜索路径(o.源文件), null, o.语言, o.模式,
        null, "", 目标.名);
}

private void 写出中间表示(string 输出, string 文本)
{
    try
    {
        const 输出目录 = dirName(输出);
        if (输出目录.length > 0 && !exists(输出目录))
            mkdirRecurse(输出目录);
        write(输出, 文本);
    }
    catch (Exception e)
    {
        throw new Exception("无法写入中间表示文件“" ~ 输出 ~ "”：" ~ e.msg);
    }
}

int 命令转译(string[] 参数)
{
    auto o = 解析选项(参数, false, true);
    if (!exists(o.源文件))
    {
        stderr.writeln("找不到源文件：" ~ o.源文件);
        return 1;
    }

    try
    {
        中间模块 模块;
        if (o.最终)
        {
            auto 目标 = 解析目标(o.目标);
            模块 = 构建最终模块(o.源文件, 搜索路径(o.源文件), null, o.语言,
                o.模式, null, "", 目标);
        }
        else
        {
            // 默认仅导出用户程序降级后的未链接中间表示，不加载运行库。
            模块 = 降级用户程序(o.源文件, 搜索路径(o.源文件), null, o.语言,
                o.模式, null, "");
        }
        auto 文本 = 转储模块(模块);
        auto 输出 = o.输出.length > 0 ? o.输出 : setExtension(o.源文件, "ir");
        写出中间表示(输出, 文本);
        writeln("已生成中间表示文件：" ~ 输出);
        return 0;
    }
    catch (诊断集合 e)
    {
        throw e;
    }
    catch (诊断错误 e)
    {
        throw e;
    }
    catch (Exception e)
    {
        stderr.writeln(e.msg);
        return 1;
    }
}

int 命令检查(string[] 参数)
{
    auto o = 解析选项(参数, true);
    if (!exists(o.源文件))
    {
        auto 说明 = "找不到源文件：" ~ o.源文件;
        if (o.JSON)
            writeln(检查失败JSON(o.源文件, 说明));
        else
            stderr.writeln(说明);
        return 1;
    }
    try
    {
        分析源文件(o.源文件, 搜索路径(o.源文件), true, null, o.语言);
        if (o.JSON)
            writeln(检查成功JSON(o.源文件));
        else
            writeln("检查通过：" ~ o.源文件);
        return 0;
    }
    catch (诊断集合 e)
    {
        if (o.JSON)
        {
            writeln(诊断列表JSON(e.错误, o.源文件));
            return 1;
        }
        throw e;
    }
    catch (诊断错误 e)
    {
        if (o.JSON)
        {
            writeln(诊断JSON(e, o.源文件));
            return 1;
        }
        throw e;
    }
    catch (Exception e)
    {
        if (o.JSON)
        {
            writeln(检查失败JSON(o.源文件, e.msg, "Y0001"));
            return 1;
        }
        throw e;
    }
}

int 命令语法树(string[] 参数)
{
    auto o = 解析选项(参数);
    if (!exists(o.源文件))
    {
        stderr.writeln("找不到源文件：" ~ o.源文件);
        return 1;
    }
    auto 树 = 分析源文件(o.源文件, 搜索路径(o.源文件), false, null, o.语言);
    writeln(转JSON(树));
    return 0;
}
