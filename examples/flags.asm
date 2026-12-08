; 0xFFFF + 1 wraps to 0. Expected FLAGS=0057, AX=0000.
bits 16
    mov ax, 0xFFFF
    mov bx, 1
    add ax, bx
    hlt
