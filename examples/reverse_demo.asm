; A compact demonstration of CPU + memory + screen rollback.
; --segmented: DS:0200 = 20200h; watch 20200, reverse the store, run again.
; Reverse HLT and the last INT to see the virtual display return to blank.
bits 16
org 0
    mov ax, 0x1234
    mov [0x0200], ax
    mov ah, 0x0e
    mov al, 'A'
    int 0x10
    hlt
