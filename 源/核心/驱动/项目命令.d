module 驱动.项目命令;

import std.algorithm.sorting : sort;
import std.array : join;
import std.file : SpanMode, dirEntries, exists, getcwd, isDir, isFile;
import std.path : extension, setExtension;
import std.stdio : stderr, writeln;

import 公共.诊断 : 诊断错误, 诊断集合, 检查成功JSON, 检查失败JSON, 诊断JSON, 诊断列表JSON;
import 公共.目标模型 : 解析目标;
import 驱动.查找路径 : 搜索路径;
import 驱动.项目.选项 : 项目选项, 解析项目选项, 加载项目;
import 驱动.项目.操作 : 执行构建, 运行程序, 目标输出;
import 驱动.项目.布局 : 默认测试输出路径;
import 驱动.项目.依赖解析 : 项目自身模块路径, 项目包搜索路径;
import 驱动.项目模型 : 项目配置;
import 驱动.项目包规则 : 项目包规则;
import 驱动.项目锁 : 写入锁文件;
import 驱动.项目缓存 : 清理项目;
import 驱动.项目模板 : 新建项目;
import 驱动.裸机工具 : 裸机打包工具缺失;
import 驱动.裸机运行 : 运行裸机;
import 前端.分析 : 分析源文件;
import 前端.包边界 : 包归属;

int 命令构建(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, false, false, true);
    auto 项目 = 加载项目(选项.清单);
    auto 后端 = 选项.已指定后端 ? 选项.后端 : 项目.后端;
    auto 输出 = 目标输出(项目.输出, 选项.目标);
    return 执行构建(项目, 项目.入口, 输出, "构建", 选项.强制, 选项.模式,
        选项.目标, 后端);
}

int 命令运行(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, true, false, true);
    auto 目标 = 解析目标(选项.目标);
    if (目标.交叉)
    {
        stderr.writeln("目标“" ~ 目标.名 ~ "”是交叉编译目标，生成的可执行文件不能在本机运行。");
        return 1;
    }
    auto 项目 = 加载项目(选项.清单);
    if (目标.裸机 && 选项.程序参数.length > 0)
    {
        stderr.writeln("裸机目标不接受程序参数。");
        return 1;
    }
    auto 后端 = 选项.已指定后端 ? 选项.后端 : 项目.后端;
    auto 输出 = 目标输出(项目.输出, 选项.目标);
    auto 状态 = 执行构建(项目, 项目.入口, 输出, "构建", 选项.强制, 选项.模式,
        选项.目标, 后端, true);
    if (状态 != 0)
        return 状态;
    if (目标.裸机)
    {
        auto 缺失 = 裸机打包工具缺失();
        if (缺失.length > 0)
        {
            stderr.writeln("无法运行裸机程序，缺少" ~ 缺失.join("、") ~ "。");
            return 1;
        }
        auto 镜像 = setExtension(输出, "iso");
        if (!exists(镜像) || !isFile(镜像))
        {
            stderr.writeln("找不到裸机镜像：" ~ 镜像);
            return 1;
        }
        return 运行裸机(镜像);
    }
    return 运行程序(项目, 输出, 选项.程序参数);
}

int 命令测试(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, false, false, true);
    auto 目标 = 解析目标(选项.目标);
    if (目标.交叉)
    {
        stderr.writeln("目标“" ~ 目标.名 ~ "”是交叉编译目标，生成的可执行文件不能在本机运行。");
        return 1;
    }
    auto 项目 = 加载项目(选项.清单);
    if (!exists(项目.测试入口) || !isFile(项目.测试入口))
    {
        stderr.writeln("找不到测试入口：" ~ 项目.测试入口);
        return 1;
    }
    auto 后端 = 选项.已指定后端 ? 选项.后端 : 项目.后端;
    auto 输出 = 目标输出(默认测试输出路径(项目.根目录, 项目.名称), 选项.目标);
    auto 状态 = 执行构建(项目, 项目.测试入口, 输出, "测试", 选项.强制, 选项.模式,
        选项.目标, 后端);
    if (状态 != 0)
        return 状态;
    if (目标.裸机)
    {
        auto 缺失 = 裸机打包工具缺失();
        if (缺失.length > 0)
        {
            stderr.writeln("无法运行裸机程序，缺少" ~ 缺失.join("、") ~ "。");
            return 1;
        }
        auto 镜像 = setExtension(输出, "iso");
        if (!exists(镜像) || !isFile(镜像))
        {
            stderr.writeln("找不到裸机镜像：" ~ 镜像);
            return 1;
        }
        状态 = 运行裸机(镜像);
    }
    else
        状态 = 运行程序(项目, 输出, []);
    if (状态 == 0)
        writeln("测试通过。");
    return 状态;
}

int 命令清理(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, false);
    auto 项目 = 加载项目(选项.清单, false, false);
    清理项目(项目);
    writeln("已清理：" ~ 项目.构建目录);
    return 0;
}

int 命令锁定(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, false);
    auto 项目 = 加载项目(选项.清单, false);
    写入锁文件(项目);
    writeln("已写入锁文件：" ~ 项目.锁文件);
    return 0;
}

private string[] 项目源文件(项目配置 项目)
{
    bool[string] 已见;
    string[] 结果;

    void 收集(string 根)
    {
        if (!exists(根) || !isDir(根))
            return;
        foreach (项; dirEntries(根, SpanMode.depth))
        {
            if (!项.isFile || extension(项.name) != ".雅" || (项.name in 已见))
                continue;
            已见[项.name] = true;
            结果 ~= 项.name;
        }
    }

    收集(项目.根目录);
    foreach (路径; 项目.模块路径)
        收集(路径);
    auto 依赖名 = 项目.依赖表.keys;
    依赖名.sort;
    foreach (名; 依赖名)
    {
        收集(项目.依赖表[名].根目录);
        foreach (路径; 项目.依赖表[名].模块路径)
            收集(路径);
    }
    if (!(项目.入口 in 已见))
        结果 ~= 项目.入口;
    结果.sort;
    return 结果;
}

int 命令检查项目(string[] 参数)
{
    auto 选项 = 解析项目选项(参数, false, true);
    auto 目标 = 选项.清单.length > 0 ? 选项.清单 : "项目";
    string 当前文件 = 目标;
    try
    {
        auto 项目 = 加载项目(选项.清单);
        目标 = 项目.根目录;
        当前文件 = 项目.入口;
        auto 文件列表 = 项目源文件(项目);
        auto 规则表 = 项目包规则(项目);
        auto 包搜索 = 项目包搜索路径(项目);
        诊断错误[] 诊断集;
        bool[string] 已见诊断;
        bool[string] 已分析语言;
        void 加入诊断(诊断错误 e)
        {
            if (e.文件.length == 0)
                e.文件 = 当前文件;
            auto 键 = e.文件 ~ "\n" ~ e.代码 ~ "\n" ~ e.msg;
            if (键 !in 已见诊断)
            {
                已见诊断[键] = true;
                诊断集 ~= e;
            }
        }
        string[] 待分析;
        bool[string] 已排队;
        待分析 ~= 项目.入口;
        已排队[项目.入口] = true;
        foreach (文件; 文件列表)
        {
            if (文件 in 已排队)
                continue;
            已排队[文件] = true;
            待分析 ~= 文件;
        }
        foreach (文件; 待分析)
        {
            if (文件 in 已分析语言)
                continue;
            当前文件 = 文件;
            auto 模块路径 = 项目自身模块路径(项目) ~ 搜索路径(文件);
            auto 起始包 = 文件 == 项目.入口 ? 项目.名称 : 包归属(文件, 规则表, 项目.名称);
            string[string] 本次语言;
            try
                分析源文件(文件, 模块路径, true, 包搜索, 项目.语言, &本次语言,
                    规则表, 起始包);
            catch (诊断集合 e)
            {
                foreach (子; e.错误)
                    加入诊断(子);
            }
            catch (诊断错误 e)
            {
                加入诊断(e);
            }
            foreach (路径; 本次语言.keys)
                已分析语言[路径] = true;
        }
        if (诊断集.length > 0)
        {
            if (选项.JSON)
                writeln(诊断列表JSON(诊断集, 目标));
            else
                foreach (e; 诊断集)
                    stderr.writeln(e.msg);
            return 1;
        }
        if (选项.JSON)
            writeln(检查成功JSON(目标));
        else
            writeln("检查通过：" ~ 目标);
        return 0;
    }
    catch (诊断错误 e)
    {
        if (选项.JSON)
        {
            writeln(诊断JSON(e, 当前文件));
            return 1;
        }
        throw e;
    }
    catch (Exception e)
    {
        if (选项.JSON)
        {
            writeln(检查失败JSON(当前文件, e.msg, "Y4001"));
            return 1;
        }
        throw e;
    }
}

int 命令新建(string[] 参数)
{
    if (参数.length != 1)
        throw new Exception("用法：雅言 新建 项目名称");
    auto 根目录 = 新建项目(getcwd(), 参数[0]);
    writeln("已创建项目：" ~ 根目录);
    return 0;
}
