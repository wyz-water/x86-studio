; Write five 16-bit numbers into guest memory; sum them and double via CALL.
; Expected AX=001E, CX=0000, BX=2000, SI=000A, SP=FFFE.
; Inspect 2000h (01 00 02 00 03 00 04 00 05 00), 2010h (1E 00).
bits 16
    mov bx, 0x2000
    mov si, 0
    mov cx, 5
    mov ax, 1
fill:
    mov [bx+si], ax
    add si, 2
    inc ax
    loop fill
    xor ax, ax
    xor si, si
    mov cx, 5
sum:
    add ax, [bx+si]
    add si, 2
    loop sum
    call double_sum
    mov [0x2010], ax
    hlt
double_sum:
    add ax, ax
    ret
