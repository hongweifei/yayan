module 前端.语法.编译状态;

/// 一次编译中共享的全局状态。
class 编译上下文
{
    int[string] 函数表;
    bool[string] 已导入;
    string[] 搜索路径;
    string[][string] 包搜索路径;
}
