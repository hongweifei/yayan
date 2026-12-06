module 基础.诊断;

import 基础.诊断目录 : 诊断位置, 诊断说明;

/// 编译器按单线程运行；导入模块分析期间保存并恢复该值。
private string 当前诊断语言 = "中文";

/// 设置当前源码语言。诊断位置与已登记的消息按该语言输出。
void 设诊断语言(string 语言)
{
    当前诊断语言 = 语言;
}

/// 读取当前源码语言。
string 诊断语言()
{
    return 当前诊断语言;
}

/// 带位置的编译错误。消息格式与命令行输出保持一致。
class 编译错误 : Exception
{
    int 行;
    int 列;
    string 说明;

    this(int 行, int 列, string 说明)
    {
        super(诊断位置(当前诊断语言, 行, 列) ~ 诊断说明(说明, 当前诊断语言));
        this.行 = 行;
        this.列 = 列;
        this.说明 = 说明;
    }
}

/// 在指定位置抛出编译错误。
void 抛错(int 行, int 列, string 说明)
{
    throw new 编译错误(行, 列, 说明);
}
