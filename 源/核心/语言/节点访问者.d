module 语言.节点访问者;

import 语言.语法树 : 节点, 节点类;

/// 语法树访问者。节点类到处理方法的映射集中在“接受”中，
/// 各消费者实现自己需要的处理方法，其余方法按业务写空实现。
interface 节点访问者
{
    void 访问程序(ref 节点 n);
    void 访问语句组(ref 节点 n);
    void 访问声明(ref 节点 n);
    void 访问赋值(ref 节点 n);
    void 访问输出(ref 节点 n);
    void 访问条件(ref 节点 n);
    void 访问当循环(ref 节点 n);
    void 访问计数循环(ref 节点 n);
    void 访问遍历循环(ref 节点 n);
    void 访问函数定义(ref 节点 n);
    void 访问返回(ref 节点 n);
    void 访问跳出(ref 节点 n);
    void 访问继续(ref 节点 n);
    void 访问注释(ref 节点 n);
    void 访问表达式语句(ref 节点 n);
    void 访问字面数(ref 节点 n);
    void 访问字面文(ref 节点 n);
    void 访问字面真伪(ref 节点 n);
    void 访问字面空(ref 节点 n);
    void 访问名称(ref 节点 n);
    void 访问一元(ref 节点 n);
    void 访问二元(ref 节点 n);
    void 访问调用(ref 节点 n);
    void 访问表字面(ref 节点 n);
    void 访问记录定义(ref 节点 n);
    void 访问映射定义(ref 节点 n);
    void 访问枚举定义(ref 节点 n);
    void 访问枚举字面(ref 节点 n);
    void 访问类型判断(ref 节点 n);
    void 访问细化定义(ref 节点 n);
    void 访问细化校验(ref 节点 n);
    void 访问常量声明(ref 节点 n);
    void 访问公开声明(ref 节点 n);
    void 访问模块初始化(ref 节点 n);
    void 访问尝试(ref 节点 n);
    void 访问出错(ref 节点 n);
    void 访问报错(ref 节点 n);
    void 访问离开时(ref 节点 n);
}

void 接受(ref 节点 n, 节点访问者 访问者)
{
    final switch (n.类)
    {
        case 节点类.程序: 访问者.访问程序(n); break;
        case 节点类.语句组: 访问者.访问语句组(n); break;
        case 节点类.声明: 访问者.访问声明(n); break;
        case 节点类.赋值: 访问者.访问赋值(n); break;
        case 节点类.输出: 访问者.访问输出(n); break;
        case 节点类.条件: 访问者.访问条件(n); break;
        case 节点类.当循环: 访问者.访问当循环(n); break;
        case 节点类.计数循环: 访问者.访问计数循环(n); break;
        case 节点类.遍历循环: 访问者.访问遍历循环(n); break;
        case 节点类.函数定义: 访问者.访问函数定义(n); break;
        case 节点类.返回: 访问者.访问返回(n); break;
        case 节点类.跳出: 访问者.访问跳出(n); break;
        case 节点类.继续: 访问者.访问继续(n); break;
        case 节点类.注释: 访问者.访问注释(n); break;
        case 节点类.表达式语句: 访问者.访问表达式语句(n); break;
        case 节点类.字面数: 访问者.访问字面数(n); break;
        case 节点类.字面文: 访问者.访问字面文(n); break;
        case 节点类.字面真伪: 访问者.访问字面真伪(n); break;
        case 节点类.字面空: 访问者.访问字面空(n); break;
        case 节点类.名称: 访问者.访问名称(n); break;
        case 节点类.一元: 访问者.访问一元(n); break;
        case 节点类.二元: 访问者.访问二元(n); break;
        case 节点类.调用: 访问者.访问调用(n); break;
        case 节点类.表字面: 访问者.访问表字面(n); break;
        case 节点类.记录定义: 访问者.访问记录定义(n); break;
        case 节点类.映射定义: 访问者.访问映射定义(n); break;
        case 节点类.枚举定义: 访问者.访问枚举定义(n); break;
        case 节点类.枚举字面: 访问者.访问枚举字面(n); break;
        case 节点类.类型判断: 访问者.访问类型判断(n); break;
        case 节点类.细化定义: 访问者.访问细化定义(n); break;
        case 节点类.细化校验: 访问者.访问细化校验(n); break;
        case 节点类.常量声明: 访问者.访问常量声明(n); break;
        case 节点类.公开声明: 访问者.访问公开声明(n); break;
        case 节点类.模块初始化: 访问者.访问模块初始化(n); break;
        case 节点类.尝试: 访问者.访问尝试(n); break;
        case 节点类.出错: 访问者.访问出错(n); break;
        case 节点类.报错: 访问者.访问报错(n); break;
        case 节点类.离开时: 访问者.访问离开时(n); break;
    }
}
