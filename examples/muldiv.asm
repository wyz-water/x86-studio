; 16 * 16 = 256; divide by 17 => quotient AL=0F, remainder AH=01.
; Expected AX=010F and BX=0011.
bits 16
    mov al, 16
    mov bl, 16
    mul bl
    mov bl, 17
    div bl
    hlt
