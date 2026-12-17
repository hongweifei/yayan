module 后端.中间表示.优化.契约;

/// 九个值二元运算角色到原始函数键的映射。
/// 字段为空表示不启用该角色的快速运算展开。
struct 快速运算契约
{
    string 加;
    string 减;
    string 乘;
    string 等于;
    string 不等于;
    string 小于;
    string 小于等于;
    string 大于;
    string 大于等于;
}
