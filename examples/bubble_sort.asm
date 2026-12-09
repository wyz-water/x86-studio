; Sort five unsigned words in DS:0200. Expected: 1,2,3,4,5.
bits 16
org 0
mov bx, 0x0200
mov word [bx], 5
mov word [bx+2], 1
mov word [bx+4], 4
mov word [bx+6], 2
mov word [bx+8], 3
mov dx, 4
outer:
    xor si, si
    mov cx, dx
inner:
    mov ax, [bx+si]
    mov di, [bx+si+2]
    cmp ax, di
    jbe ordered
    mov [bx+si], di
    mov [bx+si+2], ax
ordered:
    add si, 2
    loop inner
    dec dx
    jnz outer
mov ax, [bx]
hlt
