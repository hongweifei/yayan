module 驱动.项目.布局;

import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, setExtension;

import 公共.主机平台 : 可执行后缀;

enum string 清单文件名 = "项目.json";
enum string 锁文件名 = "项目.lock.json";
enum string 构建目录名 = "构建";
enum string 源码目录名 = "源";
enum string 模块目录名 = "模块";
enum string 测试目录名 = "测试";
enum string 默认入口相对路径 = "源/主程序.雅";
enum string 默认测试入口相对路径 = "测试/主程序.雅";

/// 清单路径所在的项目根目录（规范化绝对路径）。
string 项目根目录(string 清单路径)
{
    return buildNormalizedPath(absolutePath(dirName(清单路径)));
}

/// 项目根目录下的清单、锁、构建、源码、模块与测试目录路径。
string 项目清单路径(string 项目根)
{
    return buildPath(项目根, 清单文件名);
}

string 锁文件路径(string 项目根)
{
    return buildPath(项目根, 锁文件名);
}

string 构建目录路径(string 项目根)
{
    return buildPath(项目根, 构建目录名);
}

string 源码目录路径(string 项目根)
{
    return buildPath(项目根, 源码目录名);
}

string 模块目录路径(string 项目根)
{
    return buildPath(项目根, 模块目录名);
}

string 测试目录路径(string 项目根)
{
    return buildPath(项目根, 测试目录名);
}

/// 将清单中的相对路径解析为项目内规范化绝对路径。
string 项目路径(string 根, string 路径)
{
    if (路径.length == 0)
        return 根;
    import std.path : isAbsolute;
    auto 结果 = isAbsolute(路径) ? 路径 : buildPath(根, 路径);
    return buildNormalizedPath(absolutePath(结果));
}

string 默认入口路径(string 项目根)
{
    return 项目路径(项目根, 默认入口相对路径);
}

string 默认测试入口路径(string 项目根)
{
    return 项目路径(项目根, 默认测试入口相对路径);
}

/// 未配置输出路径时的默认构建产物路径。
string 默认输出路径(string 项目根, string 项目名称)
{
    return buildPath(构建目录路径(项目根), 项目名称) ~ 可执行后缀();
}

/// 测试入口的默认构建产物路径。
string 默认测试输出路径(string 项目根, string 项目名称)
{
    return setExtension(buildPath(构建目录路径(项目根), 测试目录名, 项目名称),
        可执行后缀());
}

/// 项目缓存摘要文件路径。
string 缓存摘要文件(string 构建目录, string 类别)
{
    return buildPath(构建目录, "." ~ 类别 ~ "摘要");
}
