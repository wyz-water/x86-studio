; Signed division, signed multiplication, and bit shifts.
; SI = -2 (remainder), DX = -120, BX = 4000h, AX = 0.
bits 16
org 0
    mov ax, -17
    cwd
    mov bx, 5
    idiv bx
    mov si, dx
    mov ax, -20
    mov bl, 6
    imul bl
    mov dx, ax
    mov ax, 0x8001
    shl ax, 1
    mov cl, 2
    sar ax, cl
    mov bx, 0x8001
    shr bx, 1
    hlt
