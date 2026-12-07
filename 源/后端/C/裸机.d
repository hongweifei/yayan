module 后端.C.裸机;

/// 编译期读取 x86_64 裸机启动代码、平台实现与链接脚本，随编译器一起分发。
enum 启动源 = import("启动.S");
enum 平台源 = import("平台.c");
enum 链接脚本 = import("链接.ld");
enum 引导配置 = import("limine.conf");
