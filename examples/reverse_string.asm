; Reverse ASCII ABCDE in DS:0200 -> EDCBA. Print through BIOS.
bits 16
org 0
mov word [0x0200], 0x4241
mov word [0x0202], 0x4443
mov byte [0x0204], 'E'
mov si, 0x0200
mov di, 0x0204
mov cx, 2
swap:
    mov al, [si]
    mov bl, [di]
    mov [si], bl
    mov [di], al
    inc si
    dec di
    loop swap
mov si, 0x0200
mov cx, 5
print:
    mov al, [si]
    mov ah, 0x0e
    int 0x10
    inc si
    loop print
hlt
