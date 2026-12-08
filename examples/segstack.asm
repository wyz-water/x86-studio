; Run with --segmented. A near CALL uses SS:SP and restores SP.
; BP accesses local stack data in SS while DS points elsewhere.
bits 16
org 0
    mov ax, 7
    push ax
    call twice
    pop bx
    hlt
 twice:
    push bp
    mov bp, sp
    mov ax, [bp+4]
    add ax, ax
    pop bp
    ret
