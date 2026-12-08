; Run with --segmented. CS=1000h, DS=2000h, ES=3000h, SS=4000h.
; DS:0100 and ES:00F0 refer to the same byte when ES=2001h.
bits 16
org 0
    mov ax, 0x1234
    mov [0x0100], ax
    mov ax, 0x2001
    mov es, ax
    mov dx, [es:0x00f0]
    mov bp, 0x1000
    mov word [bp], 0xBEEF       ; BP selects SS, not DS
    mov bx, [ss:0x1000]
    push ds
    pop es
    mov ax, 0xFFFF
    mov ds, ax
    mov byte [0x000f], 0xAB    ; physical FFFFFh
    mov byte [0x0010], 0xCD    ; physical 00000h (20-bit wrap)
    mov al, [0x000f]
    mov ah, [0x0010]
    hlt
