# Independent GNU as reference for the static x86-64 caller. Only the test
# reads these bytes. The guest image always comes from the Mach-O builder.
.text
    movl $0x2000004, %eax
    movl $-1, %edi
    leaq .Lmessage(%rip), %rsi
    movl $.Llength, %edx
    clc
    syscall
    jnc .Lfailed
    cmpq $9, %rax                 # EBADF
    jne .Lfailed
    cmpq $10, %rdx                # The failed call must leave the count intact.
    jne .Lfailed

    movl $0x2000004, %eax
    movl $1, %edi                 # Reuse RSI and RDX for the successful retry.
    stc
    syscall
    jc .Lfailed
    cmpq $10, %rax
    jne .Lfailed
    testq %rdx, %rdx
    jne .Lfailed

    movl $0x2000001, %eax
    xorl %edi, %edi
    syscall
.Lfailed:
    ud2
.Lmessage:
    .ascii "anomalous\n"
.set .Llength, . - .Lmessage
