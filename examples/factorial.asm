; Self-assembler demo: calculate 5!, using a forward call and backward LOOP.
; Expected AX=0078, CX=0000, DX=0000, BX=2100, SP=FFFE.
; Memory at 2100h: 78 00 (120 decimal).
bits 16
org 0
    mov ax, 1
    mov cx, 5
    call factorial
    mov bx, 0x2100
    mov [bx], ax
    hlt
factorial:
    mul cx
    loop factorial
    ret
