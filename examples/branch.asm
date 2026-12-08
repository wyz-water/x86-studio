; Check CMP/JE, subtraction and XOR.
; Expected AX=0000, BX=0003, DX=0007, FLAGS=0046.
bits 16
    mov ax, 3
    mov bx, 3
    cmp ax, bx
    je short equal
    mov dx, 0xDEAD
    hlt
equal:
    mov dx, 7
    sub ax, bx
    xor ax, ax
    hlt
