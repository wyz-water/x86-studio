; First ten Fibonacci numbers stored as words in DS:0200.
; AX=55 (the next number), last stored word=34.
bits 16
org 0
xor ax, ax
mov bx, 1
mov si, 0x0200
mov cx, 10
again:
    mov [si], ax
    mov dx, ax
    add dx, bx
    mov ax, bx
    mov bx, dx
    add si, 2
    loop again
hlt
