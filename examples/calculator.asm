; Single-digit addition. Queue e.g. 7+8 then Enter; screen: 7+8=15.
; Only ASCII digit + digit + CR accepted; exit code 01 on invalid input.
bits 16
org 0
mov ah, 1
int 0x21
cmp al, '0'
jb bad
cmp al, '9'
ja bad
sub al, '0'
mov bl, al
mov ah, 1
int 0x21
cmp al, '+'
jne bad
mov ah, 1
int 0x21
cmp al, '0'
jb bad
cmp al, '9'
ja bad
sub al, '0'
add bl, al
mov ah, 1
int 0x21
cmp al, 13
jne bad
mov dl, 10
mov ah, 2
int 0x21
mov dl, '='
mov ah, 2
int 0x21
xor ax, ax
mov al, bl
mov cl, 10
div cl
mov bh, ah
test al, al
jz units
mov dl, al
add dl, '0'
mov ah, 2
int 0x21
units:
mov dl, bh
add dl, '0'
mov ah, 2
int 0x21
mov ax, 0x4c00
int 0x21
bad:
mov dl, '?'
mov ah, 2
int 0x21
mov ax, 0x4c01
int 0x21
