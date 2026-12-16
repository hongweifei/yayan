module 驱动.平台;

version (Windows)
    enum 是Windows = true;
else
    enum 是Windows = false;

/// 当前平台可执行文件的后缀。Windows 使用“.exe”，其余平台为空串。
string 可执行后缀()
{
    return 是Windows ? ".exe" : "";
}

/// 当前平台 PATH 环境变量的目录分隔符。
string 路径分隔符()
{
    return 是Windows ? ";" : ":";
}
