; Euclidean algorithm, gcd(252,105)=21, AX=0015h.
bits 16
org 0
mov ax, 252
mov bx, 105
again:
    test bx, bx
    jz done
    xor dx, dx
    div bx
    mov ax, bx
    mov bx, dx
    jmp short again
done:
    mov [0x0200], ax
    hlt
