; Run with --segmented. Copy ABCD from DS:0100 to ES:0200,
; compare the two buffers, then find C using REPNE SCASB.
bits 16
org 0
    mov word [0x0100], 0x4241
    mov word [0x0102], 0x4443
    mov si, 0x0100
    mov di, 0x0200
    mov cx, 4
    cld
    rep movsb
    mov si, 0x0100
    mov di, 0x0200
    mov cx, 4
    repe cmpsb
    mov al, 0x43
    mov di, 0x0200
    mov cx, 4
    repne scasb
    hlt
