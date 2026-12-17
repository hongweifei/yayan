module 后端.中间表示.链接契约;

/// 运行库钩子角色到函数键的契约映射。
/// 字段为空表示契约不提供该钩子；模块要求钩子时每个角色都必须提供。
struct 链接契约
{
    string 初始化;
    string 设置参数;
    string 关闭;
    string 进入函数;
    string 离开函数;
    string 设置位置;
    string 作用域标记;
    string 作用域绑定;
    string 作用域释放;
    string 注册全局;
}
