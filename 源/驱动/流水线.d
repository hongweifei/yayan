module 驱动.流水线;

import std.file : exists, getcwd, mkdirRecurse, remove, rmdirRecurse, thisExePath, write;
import std.format : format;
import std.path : absolutePath, buildPath, dirName, setExtension, stripExtension;
import std.process : environment, execute;
import std.random : uniform;
import std.stdio;

import 后端.C.后端 : C后端;
import 基础.诊断 : 诊断错误, 诊断集合, 检查成功JSON, 检查失败JSON, 诊断JSON, 诊断列表JSON;
import 前端.分析;
import 前端.编译状态 : 包规则;
import 前端.语法.语法树JSON : 转JSON;
import 驱动.构建模式 : 构建模式;
import 驱动.命令行;
import 驱动.平台 : 默认可执行文件, 可执行后缀;
import 驱动.目标 : 编译目标, 解析目标;
import 驱动.工具链;
import 驱动.裸机 : 编译裸机;

/// 先查环境变量指定的标准库目录，再查源文件目录、可执行文件相邻目录与当前目录。
string[] 搜索路径(string 源文件)
{
    string[] 路;
    auto 环境 = environment.get("YAYAN_STDLIB");
    if (环境.length == 0)
        环境 = environment.get("雅言标准库");
    if (环境.length > 0)
        路 ~= 环境;
    路 ~= absolutePath(源文件).dirName;
    auto 程序目录 = thisExePath.dirName;
    路 ~= buildPath(程序目录, "..", "标准库");
    路 ~= buildPath(程序目录, "标准库");
    路 ~= buildPath(程序目录, "..", "share", "雅言", "标准库");
    路 ~= buildPath(getcwd(), "标准库");
    return 路;
}

/// 删除构建用的临时目录，失败时忽略。
private void 清理目录(string 目录)
{
    try
        rmdirRecurse(目录);
    catch (Exception)
    {
    }
}

private void 清理临时C(bool 临时, string C文件)
{
    if (!临时)
        return;
    try
        remove(C文件);
    catch (Exception e)
    {
    }
}

int 编译到(string 源文件, string 输出, string[] 模块路径, bool 保留C = false,
    string[][string] 包搜索路径 = null, string 语言 = "中文",
    构建模式 模式 = 构建模式.标准, 包规则[string] 包规则表 = null,
    string 根包名 = "", string 目标名 = "宿主")
{
    if (!exists(源文件))
    {
        stderr.writeln("找不到源文件：" ~ 源文件);
        return 1;
    }

    auto 树 = 分析源文件(源文件, 模块路径, true, 包搜索路径, 语言, null,
        包规则表, 根包名);
    auto C源 = (new C后端(模式 == 构建模式.调试)).生成(树);

    auto 输出目录 = dirName(输出);
    if (输出目录.length > 0 && !exists(输出目录))
        mkdirRecurse(输出目录);

    string C文件;
    bool 临时 = false;
    if (保留C)
    {
        C文件 = setExtension(输出, "c");
    }
    else
    {
        C文件 = buildPath(输出目录.length > 0 ? 输出目录 : ".", format("雅言_%08x.c", uniform(0, uint.max)));
        临时 = true;
    }
    try
        write(C文件, C源);
    catch (Exception e)
        throw new Exception("无法写入 C 源文件“" ~ C文件 ~ "”：" ~ e.msg);

    scope (exit)
        清理临时C(临时, C文件);

    auto 目标 = 解析目标(目标名);
    auto 编 = 找编译工具(目标);
    if (编.路径.length == 0)
    {
        stderr.writeln("未找到 C 编译器（clang、gcc、cc、tcc 或 cl）。");
        return 1;
    }

    auto 命令 = 编译命令(编, C文件, 输出, 模式, 目标);
    // C 编译器与 zig 的临时文件同样依赖可写的临时目录，统一放到输出目录旁。
    auto 临时基 = 输出目录.length > 0 ? 输出目录 : ".";
    auto 编译临时 = buildPath(临时基, format("雅言临时_%08x", uniform(0, uint.max)));
    mkdirRecurse(编译临时);
    scope (exit)
        清理目录(编译临时);
    string[string] 子环境 = environment.toAA;
    子环境["TMP"] = 编译临时;
    子环境["TEMP"] = 编译临时;
    if (目标.交叉)
    {
        auto zig缓存 = buildPath(临时基, "雅言-zig-缓存");
        if (("ZIG_LOCAL_CACHE_DIR" in 子环境) is null)
            子环境["ZIG_LOCAL_CACHE_DIR"] = buildPath(zig缓存, "本地");
        if (("ZIG_GLOBAL_CACHE_DIR" in 子环境) is null)
            子环境["ZIG_GLOBAL_CACHE_DIR"] = buildPath(zig缓存, "全局");
    }
    int 状态;
    string 编译器输出;
    try
    {
        auto r = execute(命令, 子环境);
        状态 = r.status;
        编译器输出 = r.output;
    }
    catch (Exception e)
    {
        throw new Exception("无法启动 C 编译器“" ~ 编.路径 ~ "”：" ~ e.msg);
    }
    if (状态 != 0)
    {
        stderr.writeln("C 编译器报告错误：");
        if (编译器输出.length > 0)
            stderr.write(编译器输出);
        return 1;
    }

    writeln("已生成可执行文件：" ~ 输出);
    return 0;
}

int 命令编译(string[] 参数)
{
    auto o = 解析选项(参数);
    if (o.目标 == "裸机")
    {
        auto 输出 = o.输出.length > 0 ? o.输出 : setExtension(o.源文件, "iso");
        return 编译裸机(o.源文件, 输出, 搜索路径(o.源文件), o.保留C, o.语言, o.模式);
    }
    auto 目标 = 解析目标(o.目标);
    auto 输出 = o.输出.length > 0 ? o.输出 : stripExtension(o.源文件) ~ 目标.后缀;
    return 编译到(o.源文件, 输出, 搜索路径(o.源文件), o.保留C, null, o.语言, o.模式,
        null, "", 目标.名);
}

int 命令转译(string[] 参数)
{
    auto o = 解析选项(参数);
    if (!exists(o.源文件))
    {
        stderr.writeln("找不到源文件：" ~ o.源文件);
        return 1;
    }
    auto 树 = 分析源文件(o.源文件, 搜索路径(o.源文件), true, null, o.语言);
    auto C源 = (new C后端(o.模式 == 构建模式.调试)).生成(树);
    auto 输出 = o.输出.length > 0 ? o.输出 : setExtension(o.源文件, "c");
    try
        write(输出, C源);
    catch (Exception e)
        throw new Exception("无法写入 C 源文件“" ~ 输出 ~ "”：" ~ e.msg);
    writeln("已生成 C 源文件：" ~ 输出);
    return 0;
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
