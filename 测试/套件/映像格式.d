module 测试.套件.映像格式;

import 测试.套件.映像格式实现.PE : 测试PE;
import 测试.套件.映像格式实现.ELF静态 : 测试ELF静态;
import 测试.套件.映像格式实现.ELF动态 : 测试ELF动态;
import 测试.套件.映像格式实现.ELF裸机 : 测试ELF裸机;
import 测试.套件.映像格式实现.MachO : 测试MachO;
import 测试.套件.映像格式实现.符号表 : 测试符号表;

/// 映像材料与三个可执行格式写出器的离线校验测试入口。
/// 按原有顺序调度 PE、ELF 静态/动态/裸机、Mach-O 以及符号表测试组。
void 测试映像格式()
{
    测试PE();
    测试ELF静态();
    测试ELF动态();
    测试ELF裸机();
    测试MachO();
    测试符号表();
}
