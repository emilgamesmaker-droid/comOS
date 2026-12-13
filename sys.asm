[bits 16]
[org 0x8C00]            ; Внешние программы грузятся по адресу 0x8C00

app_start:
    pusha
    push ds
    push es

    xor ax, ax
    mov ds, ax

.redraw:
    ; Очищаем рабочую область экрана (строки 0..22)
    mov ax, 0xB800
    mov es, ax
    xor di, di
    mov cx, 80 * 23
    mov ax, 0x0720
    rep stosw

    ; Рисуем рамку окна (строки 1..21)
    mov dh, 1
    mov dl, 5
    mov si, box_top
    mov ah, 0x1F
    call puts

    mov dh, 2
.box_loop:
    push dx
    mov dl, 5
    mov si, box_mid
    mov ah, 0x70
    call puts
    pop dx
    inc dh
    cmp dh, 21
    jl .box_loop

    mov dh, 21
    mov dl, 5
    mov si, box_bot
    mov ah, 0x70
    call puts

    ; Заголовок окна
    mov dh, 1
    mov dl, 8
    mov si, win_title
    mov ah, 0x1E
    call puts

    ; Фирменный логотип comOS справа в окне
    mov dh, 4
    mov dl, 53
    mov si, logo_1
    mov ah, 0x71
    call puts
    mov dh, 5
    mov dl, 53
    mov si, logo_2
    mov ah, 0x71
    call puts
    mov dh, 6
    mov dl, 53
    mov si, logo_3
    mov ah, 0x74
    call puts
    mov dh, 7
    mov dl, 53
    mov si, logo_4
    mov ah, 0x72
    call puts
    mov dh, 8
    mov dl, 53
    mov si, logo_5
    mov ah, 0x71
    call puts

    ; Подсказка выхода внизу окна
    mov dh, 18
    mov dl, 9
    mov si, exit_hint
    mov ah, 0x74
    call puts

    ; Цикл ожидания клавиши ESC
.wait_key:
    hlt
    mov ah, 0x01
    int 0x16
    jz .wait_key
    xor ah, ah
    int 0x16
    cmp al, 27          ; Нажат ESC?
    jne .wait_key

    pop es
    pop ds
    popa
    retf                ; Возврат обратно в ядро comOS!

; ==========================================
; ФУНКЦИИ ОТРИСОВКИ ВНЕШНЕЙ ПРОГРАММЫ
; ==========================================
puts:
    push ax
    mov bx, 0xB800
    mov es, bx
    xor ax, ax
    mov al, dh
    mov bx, 80
    mul bx
    xor bx, bx
    mov bl, dl
    add ax, bx
    shl ax, 1
    mov di, ax
    pop ax
.l: lodsb
    test al, al
    jz .d
    stosw
    jmp .l
.d: ret

; ==========================================
; ДАННЫЕ ПРОГРАММЫ
; ==========================================
box_top   db 0xC9, 68 dup(0xCD), 0xBB, 0
box_mid   db 0xBA, 68 dup(' '), 0xBA, 0
box_bot   db 0xC8, 68 dup(0xCD), 0xBC, 0

win_title db ' [ About_comOS.app (sys.bin) ] ', 0

logo_1    db '.--------------.', 0
logo_2    db '|  @@@@        |', 0
logo_3    db '| @@     comOS |', 0
logo_4    db '|  @@@@   v0   |', 0
logo_5    db '`--------------`', 0

exit_hint db 'Press [ESC] to close window and return to shell...', 0

; Дополняем внешнюю программу до 2 секторов (1024 байта)
times 1024 - ($ - $$) db 0
