; BIOS keyboard peek (ZF=1 if empty) and consuming read (wait if empty).
; BX captures flags from the peek; DX captures the character after the read.
bits 16
org 0
    mov ah, 1
    int 0x16
    pushf
    pop bx
    mov ah, 0
    int 0x16
    mov dx, ax
    hlt
