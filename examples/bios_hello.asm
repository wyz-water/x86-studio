; BIOS text services: clear the virtual screen, position the cursor,
; print text using teletype output, read the new cursor, and halt.
bits 16
org 0
    mov ax, 0x0003
    int 0x10
    mov ah, 2
    mov bx, 0
    mov dx, 0x0104
    int 0x10
    mov ah, 0x0e
    mov al, 'H'
    int 0x10
    mov al, 'i'
    int 0x10
    mov al, ','
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 'x'
    int 0x10
    mov al, '8'
    int 0x10
    mov al, '6'
    int 0x10
    mov al, '!'
    int 0x10
    mov ah, 3
    int 0x10
    hlt
