; Sum 1..5, then copy result to BX using the virtual stack.
bits 16
    mov ax, 0
    mov cx, 5
again:
    add ax, cx
    dec cx
    jnz short again
    push ax
    pop bx
    hlt
