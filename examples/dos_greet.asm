; Interactive program using the teaching DOS console services.
; Start with r, queue a name with k + Enter, resume with r, inspect with v.
; Uses DS:0100 and DS:0110 for dollar-terminated prompts, DS:0200 for a
; bounded 32-character name. The name is printed one byte at a time,
; so even a typed '$' is displayed correctly.
bits 16
org 0
    mov ax, 3
    int 0x10
    ; 'Name: $'
    mov word [0x0100], 0x614e
    mov word [0x0102], 0x656d
    mov word [0x0104], 0x203a
    mov byte [0x0106], '$'
    ; 'Hello, $'
    mov word [0x0110], 0x6548
    mov word [0x0112], 0x6c6c
    mov word [0x0114], 0x2c6f
    mov word [0x0116], 0x2420
    mov dx, 0x0100
    mov ah, 9
    int 0x21
    mov si, 0x0200
    xor cx, cx
read_name:
    mov ah, 1
    int 0x21
    cmp al, 13
    je got_name
    cmp cx, 32
    jae read_name
    mov [si], al
    inc si
    inc cx
    jmp short read_name
got_name:
    mov dl, 10
    mov ah, 2
    int 0x21
    mov dx, 0x0110
    mov ah, 9
    int 0x21
    mov si, 0x0200
    test cx, cx
    jz finish
print_name:
    mov dl, [si]
    mov ah, 2
    int 0x21
    inc si
    loop print_name
finish:
    mov ax, 0x4c00
    int 0x21
