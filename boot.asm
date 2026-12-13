[bits 16]
[org 0x7C00]

boot:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    mov [boot_drive], dl

    mov ax, 0x0003
    int 0x10
    mov ah, 0x01
    mov cx, 0x2607
    int 0x10

    mov di, 4 * 160 + 31 * 2
    mov ah, 0x0B
    mov si, ico_1
    call puts_vram

    mov di, 5 * 160 + 31 * 2
    mov ah, 0x0B
    mov si, ico_2
    call puts_vram

    mov di, 6 * 160 + 31 * 2
    mov ah, 0x0F
    mov si, ico_3
    call puts_vram

    mov di, 7 * 160 + 31 * 2
    mov ah, 0x03
    mov si, ico_4
    call puts_vram

    mov di, 8 * 160 + 31 * 2
    mov ah, 0x09
    mov si, ico_5
    call puts_vram

    xor ax, ax
    mov es, ax

    ; Читаем 17 секторов ядра с Головки 0 (сектора 2..18)
    mov ah, 0x02
    mov al, 17
    mov ch, 0
    mov cl, 2
    mov dh, 0
    mov dl, [boot_drive]
    mov bx, 0x7E00
    int 0x13
    jc disk_err

    ; Читаем 18 секторов ядра с Головки 1 (сектора 1..18)
    mov ah, 0x02
    mov al, 18
    mov ch, 0
    mov cl, 1
    mov dh, 1
    mov dl, [boot_drive]
    mov bx, 0xA000
    int 0x13
    jc disk_err

    mov cx, 18
.slide_loop:
    push cx
    mov bx, cx
    dec bx
    shl bx, 1

    mov ax, 0xB800
    mov es, ax
    mov word [es:11 * 160 + bx], 0x0720
    mov word [es:12 * 160 + bx], 0x0720
    mov word [es:13 * 160 + bx], 0x0720

    add bx, 2
    mov di, 11 * 160
    add di, bx
    mov ah, 0x0A
    mov si, c_line1
    call puts_vram

    mov di, 12 * 160
    add di, bx
    mov ah, 0x0A
    mov si, c_line2
    call puts_vram

    mov di, 13 * 160
    add di, bx
    mov ah, 0x02
    mov si, c_line3
    call puts_vram

    xor ah, ah
    int 0x1A
    mov bx, dx
.w_tick:
    xor ah, ah
    int 0x1A
    cmp dx, bx
    je .w_tick

    pop cx
    inc cx
    cmp cx, 37
    jle .slide_loop

    mov di, 16 * 160 + 37 * 2
    mov ah, 0x0E
    mov si, hello_msg
    call puts_vram

    xor ah, ah
    int 0x1A
    mov bx, dx
    add bx, 15
.w_end:
    xor ah, ah
    int 0x1A
    cmp dx, bx
    jl .w_end

    xor ax, ax
    mov es, ax
    jmp 0x0000:0x7E00

disk_err:
    mov di, 18 * 160 + 34 * 2
    mov ah, 0x0C
    mov si, err_txt
    call puts_vram
    jmp $

puts_vram:
    push bx
    push ax
    mov bx, 0xB800
    mov es, bx
    pop ax
.l: lodsb
    test al, al
    jz .d
    stosw
    jmp .l
.d: pop bx
    ret

boot_drive db 0
ico_1      db '+----------------+', 0
ico_2      db '|  .----------.  |', 0
ico_3      db '|  |  comOS   |  |', 0
ico_4      db '|  `----------`  |', 0
ico_5      db '+----------------+', 0

c_line1    db ' @@@@', 0
c_line2    db '@@     ', 0
c_line3    db ' @@@@', 0

hello_msg  db 'hello!', 0
err_txt    db 'Disk error!', 0

times 510 - ($ - $$) db 0
dw 0xAA55
