; Demonstrate Step Over / Step Out and tracked near-call stack.
; Expected AX=0007, SP=FFFE; calls at 0003h and 0007h (self-assembler).
bits 16
org 0
    mov ax, 1
    call outer
    hlt
outer:
    call inner
    add ax, 2
    ret
inner:
    add ax, 4
    ret
