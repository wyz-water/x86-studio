; Binary search in eight sorted words. Target 21 -> index 5 (AX).
; AX=FFFF if not found. Array at DS:0200, result at DS:0220.
bits 16
org 0
mov word [0x0200], 2
mov word [0x0202], 4
mov word [0x0204], 8
mov word [0x0206], 11
mov word [0x0208], 16
mov word [0x020a], 21
mov word [0x020c], 30
mov word [0x020e], 45
mov dx, 21
xor bx, bx
mov cx, 7
search:
    cmp bx, cx
    jg missing
    mov ax, bx
    add ax, cx
    shr ax, 1
    mov si, ax
    shl si, 1
    cmp [si+0x0200], dx
    je found
    jb higher
    mov cx, ax
    dec cx
    jmp short search
higher:
    mov bx, ax
    inc bx
    jmp short search
missing:
    mov ax, 0xffff
found:
    mov [0x0220], ax
    hlt
