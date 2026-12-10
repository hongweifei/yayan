/* Yayan bare-metal entry: Limine enters long mode at _start. */
.section .text
.global _start
.type _start, @function
_start:
    cli
    movq %cr0, %rax
    andq $~0x0c, %rax
    orq $0x02, %rax
    movq %rax, %cr0
    movq %cr4, %rax
    orq $0x600, %rax
    movq %rax, %cr4
    fninit
    leaq stack_top(%rip), %rsp
    xorq %rbp, %rbp
    call __libc_init_array
    xorl %edi, %edi
    xorl %esi, %esi
    call main
    movl %eax, %edi
    call yy_baremetal_finish
1:
    cli
    hlt
    jmp 1b
.size _start, . - _start

.section .bss
.align 16
stack_bottom:
    .skip 65536
stack_top:
