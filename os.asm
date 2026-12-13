[bits 16]
[org 0x7E00]

kernel:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    mov ax, 0x0003          ; текстовый режим 80x25
    int 0x10

    mov ah, 0x01            ; включаем мигающий курсор
    mov cx, 0x0607
    int 0x10

    call clear_note_buf
    call clear_calc_buf
    call init_multitasking
    sti

    call draw_window
    call init_term

; ==========================================
; ГЛАВНЫЙ ЦИКЛ UI, УСТАНОВЩИКА И ИГР
; ==========================================
shell_loop:
    call update_games_tick

    mov ah, 0x01
    int 0x16
    jz .yield
    xor ah, ah
    int 0x16

    cmp ah, 0x0F            ; Tab -> EN/RU
    je .toggle_lang

    cmp al, 27              ; Esc -> возврат в терминал
    je .focus_term

    cmp byte [focus_mode], 1
    je .to_notes
    cmp byte [focus_mode], 2
    je .to_calc
    cmp byte [focus_mode], 3
    je .to_tasks
    cmp byte [focus_mode], 4
    je .to_snake
    cmp byte [focus_mode], 5
    je .to_tetris
    cmp byte [focus_mode], 6
    je .to_gd
    cmp byte [focus_mode], 7
    je .to_install

    ; --- Ввод в терминале ---
    cmp al, 0x0D
    je .on_enter
    cmp al, 0x08
    je .on_bs
    cmp al, 32
    jl .yield
    cmp al, 126
    jg .yield

    call apply_layout

    xor bx, bx
    mov bl, [cmd_len]
    cmp bl, 25
    jge .yield

    mov [cmd_buf + bx], al
    inc byte [cmd_len]
    call term_putc
    jmp .yield

.toggle_lang:
    xor byte [ru_mode], 1
    call draw_window
    cmp byte [focus_mode], 1
    je .sync_n
    call sync_bios_cursor
    jmp .yield
.sync_n:
    call sync_note_cursor
    jmp .yield

.focus_term:
    mov byte [focus_mode], 0
    mov si, m_term_f
    call reset_term_line
    jmp .yield

.to_notes:
    call handle_notes_key
    jmp .yield
.to_calc:
    call handle_calc_key
    jmp .yield
.to_tasks:
    cmp al, 'p'
    je .toggle_bg
    cmp al, 'P'
    je .toggle_bg
    jmp .yield
.toggle_bg:
    xor byte [bg_paused], 1
    call draw_window
    jmp .yield
.to_snake:
    call handle_snake_key
    jmp .yield
.to_tetris:
    call handle_tetris_key
    jmp .yield
.to_gd:
    call handle_gd_key
    jmp .yield
.to_install:
    call handle_install_key
    jmp .yield

.on_bs:
    cmp byte [cmd_len], 0
    je .yield
    dec byte [cmd_len]
    dec byte [t_col]
    mov al, ' '
    call term_putc_stay
    jmp .yield

.on_enter:
    xor bx, bx
    mov bl, [cmd_len]
    mov byte [cmd_buf + bx], 0
    cmp byte [cmd_len], 0
    je .reset_line
    call run_cmd
    jmp .yield
.reset_line:
    mov si, m_ready
    call reset_term_line

.yield:
    hlt
    jmp shell_loop

; ==========================================
; УСТАНОВЩИК comOS НА ДИСК (Installer.app)
; ==========================================
init_installer:
    mov byte [inst_disk], 0x80
    mov byte [inst_step], 0
    ret

handle_install_key:
    cmp byte [inst_step], 0
    jne .chk_done

    cmp al, '1'
    je .sel_d0
    cmp al, '2'
    je .sel_d1
    cmp al, 0x0D
    je .start_install
    ret

.sel_d0:
    mov byte [inst_disk], 0x80
    call draw_window
    ret
.sel_d1:
    mov byte [inst_disk], 0x81
    call draw_window
    ret

.start_install:
    mov byte [inst_step], 1
    call draw_window
    call perform_disk_install
    call draw_window
    ret

.chk_done:
    cmp al, 'r'
    je .reinit
    cmp al, 'R'
    je .reinit
    ret
.reinit:
    call init_installer
    call draw_window
    ret

perform_disk_install:
    pusha
    mov ax, 0xB800
    mov es, ax

    xor cx, cx
.inst_anim:
    push cx
    mov dh, 13
    mov dl, 16
    add dl, cl
    call vram_pos
    mov word [es:di], 0x72DB

    mov bx, 0x4000
.w1:
    mov dx, 0x0400
.w2:
    dec dx
    jnz .w2
    dec bx
    jnz .w1

    pop cx
    inc cx
    cmp cx, 36
    jl .inst_anim

    ; Читаем 1-й сектор загрузчика (boot.bin) с диска загрузки в буфер 0x9000
    xor ax, ax
    mov es, ax
    mov ah, 0x02
    mov al, 1
    mov ch, 0
    mov cl, 1
    mov dh, 0
    mov dl, [0x7C00 + 509]
    mov bx, 0x9000
    int 0x13

    ; Записываем MBR (сектор 1) на целевой диск
    mov ah, 0x03
    mov al, 1
    mov ch, 0
    mov cl, 1
    mov dh, 0
    mov dl, [inst_disk]
    mov bx, 0x9000
    int 0x13
    jc .inst_fail

    ; Записываем 17 секторов ядра на Головку 0 (сектора 2..18)
    mov ah, 0x03
    mov al, 17
    mov ch, 0
    mov cl, 2
    mov dh, 0
    mov dl, [inst_disk]
    mov bx, 0x7E00
    int 0x13
    jc .inst_fail

    ; Записываем 15 секторов ядра на Головку 1 (сектора 1..15)
    mov ah, 0x03
    mov al, 15
    mov ch, 0
    mov cl, 1
    mov dh, 1
    mov dl, [inst_disk]
    mov bx, 0xA000
    int 0x13
    jc .inst_fail

    ; Подгружаем 2 сектора внешней программы sys.bin (сектора 16..17 Головки 1) в буфер 0x8C00
    mov ah, 0x02
    mov al, 2
    mov ch, 0
    mov cl, 16
    mov dh, 1
    mov dl, [0x7C00 + 509]
    mov bx, 0x8C00
    int 0x13
    jc .inst_ok_no_ext

    ; Копируем sys.bin на целевой диск (сектора 16..17 Головки 1)
    mov ah, 0x03
    mov al, 2
    mov ch, 0
    mov cl, 16
    mov dh, 1
    mov dl, [inst_disk]
    mov bx, 0x8C00
    int 0x13

.inst_ok_no_ext:
    mov byte [inst_step], 2
    popa
    ret

.inst_fail:
    mov byte [inst_step], 3
    popa
    ret
; ==========================================
; МНОГОЗАДАЧНОЕ ЯДРО (IRQ0 / INT 08h)
; ==========================================
init_multitasking:
    mov ax, [0x0020]
    mov [old_int08], ax
    mov ax, [0x0022]
    mov [old_int08 + 2], ax

    mov di, 0x9800 - 26
    mov word [di + 0], 0
    mov word [di + 2], 0
    mov word [di + 4], 0
    mov word [di + 6], 0
    mov word [di + 8], 0
    mov word [di + 10], 0
    mov word [di + 12], 0
    mov word [di + 14], 0
    mov word [di + 16], 0
    mov word [di + 18], 0
    mov word [di + 20], bg_worker_task
    mov word [di + 22], 0x0000
    mov word [di + 24], 0x0202
    mov [task1_sp], di

    mov word [0x0020], scheduler_isr
    mov word [0x0022], 0x0000
    ret

scheduler_isr:
    pushf
    call far [cs:old_int08]
    pusha
    push ds
    push es
    xor ax, ax
    mov ds, ax
    inc word [sys_ticks]
    cmp byte [current_task], 0
    je .switch_to_1
    mov [task1_sp], sp
    mov byte [current_task], 0
    mov sp, [task0_sp]
    jmp .isr_exit
.switch_to_1:
    mov [task0_sp], sp
    mov byte [current_task], 1
    mov sp, [task1_sp]
.isr_exit:
    pop es
    pop ds
    popa
    iret

bg_worker_task:
    mov ax, 0xB800
    mov es, ax
    cmp byte [bg_paused], 1
    je .paused_state
    inc word [bg_counter]
    mov bx, [bg_counter]
    and bx, 3
    mov al, [spinner_chars + bx]
    mov ah, 0x0A
    mov [es:132], ax
    cmp byte [app_id], 6
    jne .bg_sleep
    mov ax, [bg_counter]
    mov di, bg_cnt_str
    call int_to_str
    mov dh, 10
    mov dl, 32
    mov si, bg_cnt_str
    mov ah, 0x72
    call vram_puts
    jmp .bg_sleep
.paused_state:
    mov word [es:132], 0x0C50
.bg_sleep:
    hlt
    jmp bg_worker_task

; ==========================================
; ДИСПЕТЧЕР ИГРОВЫХ ТИКОВ
; ==========================================
update_games_tick:
    mov ax, [sys_ticks]
    cmp ax, [last_game_tick]
    je .ret
    mov [last_game_tick], ax

    cmp byte [app_id], 7
    je .tick_snake
    cmp byte [app_id], 8
    je .tick_tetris
    cmp byte [app_id], 9
    je .tick_gd
.ret:
    ret

.tick_snake:
    test al, 1
    jnz .ret
    call step_snake
    ret

.tick_tetris:
    and al, 7
    jnz .ret
    call step_tetris
    ret

.tick_gd:
    call step_gd
    ret

; ==========================================
; ИГРА 1: SNAKE
; ==========================================
init_snake:
    mov byte [snk_len], 4
    mov byte [snk_dir], 3
    mov byte [snk_dead], 0
    mov word [snk_score], 0
    mov byte [snk_x + 0], 20
    mov byte [snk_y + 0], 7
    mov byte [snk_x + 1], 19
    mov byte [snk_y + 1], 7
    mov byte [snk_x + 2], 18
    mov byte [snk_y + 2], 7
    mov byte [snk_x + 3], 17
    mov byte [snk_y + 3], 7
    mov byte [food_x], 28
    mov byte [food_y], 7
    ret

handle_snake_key:
    cmp al, 'r'
    je .restart
    cmp al, 'R'
    je .restart
    cmp ah, 0x48
    je .up
    cmp al, 'w'
    je .up
    cmp al, 'W'
    je .up
    cmp ah, 0x50
    je .down
    cmp al, 's'
    je .down
    cmp al, 'S'
    je .down
    cmp ah, 0x4B
    je .left
    cmp al, 'a'
    je .left
    cmp al, 'A'
    je .left
    cmp ah, 0x4D
    je .right
    cmp al, 'd'
    je .right
    cmp al, 'D'
    je .right
    ret
.restart:
    call init_snake
    call draw_window
    ret
.up:
    cmp byte [snk_dir], 1
    je .d
    mov byte [snk_dir], 0
    ret
.down:
    cmp byte [snk_dir], 0
    je .d
    mov byte [snk_dir], 1
    ret
.left:
    cmp byte [snk_dir], 3
    je .d
    mov byte [snk_dir], 2
    ret
.right:
    cmp byte [snk_dir], 2
    je .d
    mov byte [snk_dir], 3
.d: ret

step_snake:
    cmp byte [snk_dead], 1
    je .done
    xor cx, cx
    mov cl, [snk_len]
    dec cx
.shift:
    mov bx, cx
    dec bx
    mov al, [snk_x + bx]
    mov [snk_x + bx + 1], al
    mov al, [snk_y + bx]
    mov [snk_y + bx + 1], al
    loop .shift

    mov al, [snk_dir]
    cmp al, 0
    je .m_up
    cmp al, 1
    je .m_dn
    cmp al, 2
    je .m_lt
    inc byte [snk_x]
    jmp .chk_wall
.m_up:
    dec byte [snk_y]
    jmp .chk_wall
.m_dn:
    inc byte [snk_y]
    jmp .chk_wall
.m_lt:
    dec byte [snk_x]

.chk_wall:
    cmp byte [snk_x], 0
    jl .die
    cmp byte [snk_x], 40
    jge .die
    cmp byte [snk_y], 0
    jl .die
    cmp byte [snk_y], 14
    jge .die

    xor cx, cx
    mov cl, [snk_len]
    dec cx
    mov bx, 1
.self_l:
    mov al, [snk_x]
    cmp al, [snk_x + bx]
    jne .next_s
    mov al, [snk_y]
    cmp al, [snk_y + bx]
    je .die
.next_s:
    inc bx
    loop .self_l

    mov al, [snk_x]
    cmp al, [food_x]
    jne .redraw
    mov al, [snk_y]
    cmp al, [food_y]
    jne .redraw

    add word [snk_score], 10
    cmp byte [snk_len], 60
    jge .new_food
    inc byte [snk_len]
.new_food:
    mov ax, [sys_ticks]
    xor dx, dx
    mov bx, 38
    div bx
    inc dl
    mov [food_x], dl

    mov ax, [bg_counter]
    xor dx, dx
    mov bx, 12
    div bx
    inc dl
    mov [food_y], dl

.redraw:
    call draw_snake_board
.done:
    ret
.die:
    mov byte [snk_dead], 1
    call draw_snake_board
    ret

draw_snake_board:
    pusha
    mov ax, 0xB800
    mov es, ax
    mov dh, 5
.clr_r:
    mov dl, 20
    call vram_pos
    mov cx, 40
    mov ax, 0x0720
    rep stosw
    inc dh
    cmp dh, 19
    jl .clr_r

    mov dh, [food_y]
    add dh, 5
    mov dl, [food_x]
    add dl, 20
    call vram_pos
    mov word [es:di], 0x0C2A

    xor cx, cx
    mov cl, [snk_len]
    xor bx, bx
.dr_s:
    mov dh, [snk_y + bx]
    add dh, 5
    mov dl, [snk_x + bx]
    add dl, 20
    call vram_pos
    test bx, bx
    jz .head
    mov word [es:di], 0x026F
    jmp .nx
.head:
    mov word [es:di], 0x0A40
.nx:
    inc bx
    loop .dr_s

    mov ax, [snk_score]
    mov di, game_sc_str
    call int_to_str
    mov dh, 3
    mov dl, 28
    mov si, game_sc_str
    mov ah, 0x71
    call vram_puts

    cmp byte [snk_dead], 1
    jne .ret
    mov dh, 11
    mov dl, 29
    mov si, s_gameover
    mov ah, 0x4F
    call vram_puts
.ret:
    popa
    ret
; ==========================================
; ИГРА 2: TETRIS
; ==========================================
init_tetris:
    mov di, tet_grid
    mov cx, 150
    xor al, al
    rep stosb
    mov word [tet_score], 0
    mov byte [tet_dead], 0
    call spawn_tet_piece
    ret

spawn_tet_piece:
    mov byte [tet_px], 4
    mov byte [tet_py], 0
    mov byte [tet_rot], 0
    mov ax, [sys_ticks]
    and al, 3
    mov [tet_type], al
    call check_tet_coll
    jnc .ok
    mov byte [tet_dead], 1
.ok:
    ret

get_tet_blocks:
    pusha
    mov al, [tet_type]
    cmp al, 0
    je .t_o
    cmp al, 1
    je .t_i
    cmp al, 2
    je .t_t
    jmp .t_l
.t_o:
    mov word [tet_bx + 0], 0x0100
    mov word [tet_bx + 2], 0x0100
    mov word [tet_by + 0], 0x0000
    mov word [tet_by + 2], 0x0101
    jmp .done
.t_i:
    test byte [tet_rot], 1
    jnz .t_iv
    mov word [tet_bx + 0], 0x0100
    mov word [tet_bx + 2], 0x0302
    mov word [tet_by + 0], 0x0000
    mov word [tet_by + 2], 0x0000
    jmp .done
.t_iv:
    mov word [tet_bx + 0], 0x0000
    mov word [tet_bx + 2], 0x0000
    mov word [tet_by + 0], 0x0100
    mov word [tet_by + 2], 0x0302
    jmp .done
.t_t:
    mov word [tet_bx + 0], 0x0100
    mov word [tet_bx + 2], 0x0102
    mov word [tet_by + 0], 0x0000
    mov word [tet_by + 2], 0x0100
    jmp .done
.t_l:
    mov word [tet_bx + 0], 0x0100
    mov word [tet_bx + 2], 0x0202
    mov word [tet_by + 0], 0x0000
    mov word [tet_by + 2], 0x0100
.done:
    popa
    ret

check_tet_coll:
    call get_tet_blocks
    xor bx, bx
.chk_l:
    mov al, [tet_px]
    add al, [tet_bx + bx]
    cmp al, 0
    jl .coll
    cmp al, 10
    jge .coll

    mov ah, [tet_py]
    add ah, [tet_by + bx]
    cmp ah, 15
    jge .coll

    push bx
    push ax
    mov al, ah
    mov cl, 10
    mul cl
    pop dx
    xor dh, dh
    add ax, dx
    mov di, tet_grid
    add di, ax
    cmp byte [di], 0
    pop bx
    jne .coll

    inc bx
    cmp bx, 4
    jl .chk_l
    clc
    ret
.coll:
    stc
    ret

handle_tetris_key:
    cmp al, 'r'
    je .rst
    cmp al, 'R'
    je .rst
    cmp byte [tet_dead], 1
    je .done

    cmp ah, 0x4B
    je .left
    cmp al, 'a'
    je .left
    cmp al, 'A'
    je .left
    cmp ah, 0x4D
    je .right
    cmp al, 'd'
    je .right
    cmp al, 'D'
    je .right
    cmp ah, 0x48
    je .rot
    cmp al, 'w'
    je .rot
    cmp al, 'W'
    je .rot
    cmp ah, 0x50
    je .down
    cmp al, 's'
    je .down
    cmp al, 'S'
    je .down
    jmp .done

.rst:
    call init_tetris
    call draw_window
    ret
.left:
    dec byte [tet_px]
    call check_tet_coll
    jnc .dr
    inc byte [tet_px]
    jmp .done
.right:
    inc byte [tet_px]
    call check_tet_coll
    jnc .dr
    dec byte [tet_px]
    jmp .done
.rot:
    inc byte [tet_rot]
    call check_tet_coll
    jnc .dr
    dec byte [tet_rot]
    jmp .done
.down:
    call step_tetris
    ret
.dr:
    call draw_tetris_board
.done:
    ret

step_tetris:
    cmp byte [tet_dead], 1
    je .done
    inc byte [tet_py]
    call check_tet_coll
    jnc .dr

    dec byte [tet_py]
    call get_tet_blocks
    xor bx, bx
.lock_l:
    mov al, [tet_py]
    add al, [tet_by + bx]
    mov cl, 10
    mul cl
    xor dx, dx
    mov dl, [tet_px]
    add dl, [tet_bx + bx]
    add ax, dx
    mov di, tet_grid
    add di, ax
    mov byte [di], 1
    inc bx
    cmp bx, 4
    jl .lock_l

    call clear_tet_lines
    call spawn_tet_piece
.dr:
    call draw_tetris_board
.done:
    ret

clear_tet_lines:
    mov cx, 14
.row_l:
    push cx
    mov ax, cx
    mov bl, 10
    mul bl
    mov si, tet_grid
    add si, ax
    mov dx, 10
.col_l:
    cmp byte [si], 0
    je .not_full
    inc si
    dec dx
    jnz .col_l

    add word [tet_score], 100
    pop cx
    push cx
.shift_r:
    mov ax, cx
    mov bl, 10
    mul bl
    mov di, tet_grid
    add di, ax
    mov si, di
    sub si, 10
    push cx
    mov cx, 10
    rep movsb
    pop cx
    dec cx
    jnz .shift_r
    mov di, tet_grid
    mov cx, 10
    xor al, al
    rep stosb
    pop cx
    inc cx
    push cx
.not_full:
    pop cx
    dec cx
    jns .row_l
    ret

draw_tetris_board:
    pusha
    mov ax, 0xB800
    mov es, ax
    mov si, tet_grid
    xor cx, cx
.r_l:
    push cx
    mov dh, cl
    add dh, 4
    mov dl, 30
    call vram_pos
    mov cx, 10
.c_l:
    lodsb
    test al, al
    jz .emp
    mov word [es:di], 0x0B23
    jmp .nx_c
.emp:
    mov word [es:di], 0x08FA
.nx_c:
    add di, 2
    loop .c_l
    pop cx
    inc cx
    cmp cx, 15
    jl .r_l

    call get_tet_blocks
    xor bx, bx
.act_l:
    mov dh, [tet_py]
    add dh, [tet_by + bx]
    add dh, 4
    mov dl, [tet_px]
    add dl, [tet_bx + bx]
    add dl, 30
    call vram_pos
    mov word [es:di], 0x0E40
    inc bx
    cmp bx, 4
    jl .act_l

    mov ax, [tet_score]
    mov di, game_sc_str
    call int_to_str
    mov dh, 6
    mov dl, 46
    mov si, game_sc_str
    mov ah, 0x71
    call vram_puts

    cmp byte [tet_dead], 1
    jne .ret
    mov dh, 11
    mov dl, 28
    mov si, s_gameover
    mov ah, 0x4F
    call vram_puts
.ret:
    popa
    ret

; ==========================================
; ИГРА 3: GEOMETRY DASH
; ==========================================
init_gd:
    mov di, gd_track
    mov cx, 50
    xor al, al
    rep stosb
    mov byte [gd_py], 9
    mov byte [gd_vy], 0
    mov word [gd_score], 0
    mov byte [gd_dead], 0
    mov byte [gd_spawn], 15
    ret

handle_gd_key:
    cmp al, 'r'
    je .rst
    cmp al, 'R'
    je .rst
    cmp al, ' '
    je .jump
    cmp al, 'w'
    je .jump
    cmp al, 'W'
    je .jump
    cmp ah, 0x48
    je .jump
    ret
.rst:
    call init_gd
    call draw_window
    ret
.jump:
    cmp byte [gd_py], 9
    jne .d
    mov byte [gd_vy], -3
.d: ret

step_gd:
    cmp byte [gd_dead], 1
    je .done
    mov si, gd_track + 1
    mov di, gd_track
    mov cx, 49
    rep movsb

    dec byte [gd_spawn]
    jnz .no_spike
    mov byte [gd_track + 49], 1
    mov ax, [sys_ticks]
    and al, 7
    add al, 10
    mov [gd_spawn], al
    jmp .phys
.no_spike:
    mov byte [gd_track + 49], 0

.phys:
    mov al, [gd_py]
    add al, [gd_vy]
    cmp al, 9
    jl .in_air
    mov byte [gd_py], 9
    mov byte [gd_vy], 0
    jmp .chk_hit
.in_air:
    mov [gd_py], al
    inc byte [gd_vy]

.chk_hit:
    cmp byte [gd_py], 9
    jne .score_up
    cmp byte [gd_track + 6], 1
    je .die

.score_up:
    inc word [gd_score]
    call draw_gd_board
.done:
    ret
.die:
    mov byte [gd_dead], 1
    call draw_gd_board
    ret

draw_gd_board:
    pusha
    mov ax, 0xB800
    mov es, ax
    mov dh, 7
.clr_g:
    mov dl, 15
    call vram_pos
    mov cx, 50
    mov ax, 0x0720
    rep stosw
    inc dh
    cmp dh, 17
    jl .clr_g

    mov dh, 17
    mov dl, 15
    call vram_pos
    mov cx, 50
    mov ax, 0x09CD
    rep stosw

    mov dh, 16
    mov dl, 15
    call vram_pos
    mov si, gd_track
    mov cx, 50
.spk_l:
    lodsb
    test al, al
    jz .no_s
    mov word [es:di], 0x0C5E
.no_s:
    add di, 2
    loop .spk_l

    mov dh, [gd_py]
    add dh, 7
    mov dl, 21
    call vram_pos
    mov word [es:di], 0x0EDB

    mov ax, [gd_score]
    mov di, game_sc_str
    call int_to_str
    mov dh, 4
    mov dl, 28
    mov si, game_sc_str
    mov ah, 0x71
    call vram_puts

    cmp byte [gd_dead], 1
    jne .ret
    mov dh, 11
    mov dl, 32
    mov si, s_gameover
    mov ah, 0x4F
    call vram_puts
.ret:
    popa
    ret
; ==========================================
; КАЛЬКУЛЯТОР, ЗАМЕТКИ И ТЕРМИНАЛ
; ==========================================
clear_calc_buf:
    pusha
    mov di, calc_in
    mov cx, 32
    xor al, al
    rep stosb
    mov di, calc_res
    mov cx, 32
    rep stosb
    mov byte [calc_len], 0
    mov byte [calc_res], '0'
    popa
    ret

handle_calc_key:
    cmp al, 0x0D
    je .eval
    cmp al, 0x08
    je .bs
    cmp al, 'c'
    je .clr
    cmp al, 'C'
    je .clr
    cmp al, '+'
    je .add_ch
    cmp al, '-'
    je .add_ch
    cmp al, '*'
    je .add_ch
    cmp al, '/'
    je .add_ch
    cmp al, '0'
    jl .done
    cmp al, '9'
    jg .done
.add_ch:
    xor bx, bx
    mov bl, [calc_len]
    cmp bl, 24
    jge .done
    mov [calc_in + bx], al
    inc byte [calc_len]
    mov byte [calc_in + bx + 1], 0
    call draw_window
    jmp .done
.bs:
    cmp byte [calc_len], 0
    je .done
    dec byte [calc_len]
    xor bx, bx
    mov bl, [calc_len]
    mov byte [calc_in + bx], 0
    call draw_window
    jmp .done
.clr:
    call clear_calc_buf
    call draw_window
    jmp .done
.eval:
    cmp byte [calc_len], 0
    je .done
    call eval_expression
    call draw_window
.done:
    ret

eval_expression:
    pusha
    mov si, calc_in
    call parse_uint
    mov [num1], ax
    lodsb
    mov [calc_op], al
    test al, al
    jz .only_one
    call parse_uint
    mov [num2], ax
    mov ax, [num1]
    mov bx, [num2]
    mov cl, [calc_op]
    cmp cl, '+'
    je .op_add
    cmp cl, '-'
    je .op_sub
    cmp cl, '*'
    je .op_mul
    cmp cl, '/'
    je .op_div
    jmp .err
.op_add:
    add ax, bx
    jmp .to_str
.op_sub:
    sub ax, bx
    jmp .to_str
.op_mul:
    imul bx
    jmp .to_str
.op_div:
    test bx, bx
    jz .div_zero
    cwd
    idiv bx
    jmp .to_str
.only_one:
    mov ax, [num1]
.to_str:
    mov di, calc_res
    call int_to_str
    popa
    ret
.div_zero:
    mov si, s_div0
    mov di, calc_res
.cp_e:
    lodsb
    stosb
    test al, al
    jnz .cp_e
    popa
    ret
.err:
    mov word [calc_res], '0'
    popa
    ret

parse_uint:
    xor ax, ax
.p_loop:
    mov bl, [si]
    cmp bl, '0'
    jl .p_done
    cmp bl, '9'
    jg .p_done
    inc si
    sub bl, '0'
    mov cx, 10
    mul cx
    xor bh, bh
    add ax, bx
    jmp .p_loop
.p_done:
    ret

int_to_str:
    pusha
    test ax, ax
    jns .pos
    mov byte [di], '-'
    inc di
    neg ax
.pos:
    xor cx, cx
    mov bx, 10
.div_l:
    xor dx, dx
    div bx
    add dl, '0'
    push dx
    inc cx
    test ax, ax
    jnz .div_l
.pop_l:
    pop dx
    mov [di], dl
    inc di
    loop .pop_l
    mov byte [di], 0
    popa
    ret

apply_layout:
    cmp byte [ru_mode], 0
    je .done
    cmp al, 'A'
    jl .lookup
    cmp al, 'Z'
    jg .lookup
    add al, 32
.lookup:
    cmp al, 'a'
    jl .done
    cmp al, 'z'
    jg .done
    xor bx, bx
    mov bl, al
    sub bl, 'a'
    mov al, [ru_alpha + bx]
.done:
    ret

clear_note_buf:
    pusha
    mov di, note_buf
    mov cx, 14 * 64
    mov al, ' '
    rep stosb
    mov byte [note_r], 0
    mov byte [note_c], 0
    popa
    ret

handle_notes_key:
    cmp al, 0x0D
    je .n_enter
    cmp al, 0x08
    je .n_bs
    cmp al, 32
    jl .n_done
    cmp al, 126
    jg .n_done
    call apply_layout
    push ax
    xor ax, ax
    mov al, [note_r]
    shl ax, 6
    xor bx, bx
    mov bl, [note_c]
    add ax, bx
    mov di, note_buf
    add di, ax
    pop ax
    mov [di], al

    push ax
    mov dh, [note_r]
    add dh, 4
    mov dl, [note_c]
    add dl, 8
    mov bx, 0xB800
    mov es, bx
    call vram_pos
    pop ax
    mov ah, 0x70
    mov [es:di], ax

    inc byte [note_c]
    cmp byte [note_c], 64
    jl .n_sync
    mov byte [note_c], 0
    cmp byte [note_r], 13
    jge .n_sync
    inc byte [note_r]
    jmp .n_sync
.n_bs:
    cmp byte [note_c], 0
    jg .bs_col
    cmp byte [note_r], 0
    je .n_done
    dec byte [note_r]
    mov byte [note_c], 63
    jmp .bs_erase
.bs_col:
    dec byte [note_c]
.bs_erase:
    xor ax, ax
    mov al, [note_r]
    shl ax, 6
    xor bx, bx
    mov bl, [note_c]
    add ax, bx
    mov di, note_buf
    add di, ax
    mov byte [di], ' '
    mov dh, [note_r]
    add dh, 4
    mov dl, [note_c]
    add dl, 8
    mov bx, 0xB800
    mov es, bx
    call vram_pos
    mov word [es:di], 0x7020
    jmp .n_sync
.n_enter:
    mov byte [note_c], 0
    cmp byte [note_r], 13
    jge .n_sync
    inc byte [note_r]
.n_sync:
    call sync_note_cursor
.n_done:
    ret

sync_note_cursor:
    pusha
    mov ah, 0x02
    mov bh, 0
    mov dh, [note_r]
    add dh, 4
    mov dl, [note_c]
    add dl, 8
    int 0x10
    popa
    ret

run_cmd:
    mov si, cmd_buf
    mov di, s_help
    call streq
    jc .help
    mov si, cmd_buf
    mov di, s_cls
    call streq
    jc .cls
    mov si, cmd_buf
    mov di, s_close
    call streq
    jc .close
    mov si, cmd_buf
    mov di, s_wel
    call streq
    jc .wel
    mov si, cmd_buf
    mov di, s_notes
    call streq
    jc .notes
    mov si, cmd_buf
    mov di, s_calc
    call streq
    jc .calc
    mov si, cmd_buf
    mov di, s_tasks
    call streq
    jc .tasks
    mov si, cmd_buf
    mov di, s_snake
    call streq
    jc .snake
    mov si, cmd_buf
    mov di, s_tetris
    call streq
    jc .tetris
    mov si, cmd_buf
    mov di, s_gd
    call streq
    jc .gd
    mov si, cmd_buf
    mov di, s_install
    call streq
    jc .install
    mov si, cmd_buf
    mov di, s_sys
    call streq
    jc .sys
    mov si, cmd_buf
    mov di, s_sys2
    call streq
    jc .sys
    mov si, cmd_buf
    mov di, s_abt
    call streq
    jc .abt
    mov si, cmd_buf
    mov di, s_reb
    call streq
    jc .reb

    mov si, m_unk
    call reset_term_line
    ret

.help:
    mov si, m_help
    call reset_term_line
    ret
.cls:
    call clear_note_buf
    call clear_calc_buf
    call draw_window
    mov si, m_ready
    call reset_term_line
    ret
.close:
    mov byte [app_id], 0
    mov byte [focus_mode], 0
    call draw_window
    mov si, m_closed
    call reset_term_line
    ret
.wel:
    mov byte [app_id], 1
    mov byte [focus_mode], 0
    call draw_window
    mov si, m_ok
    call reset_term_line
    ret
.notes:
    mov byte [app_id], 4
    mov byte [focus_mode], 1
    call draw_window
    mov si, m_note_f
    call reset_term_line
    call sync_note_cursor
    ret
.calc:
    mov byte [app_id], 5
    mov byte [focus_mode], 2
    call draw_window
    mov si, m_calc_f
    call reset_term_line
    ret
.tasks:
    mov byte [app_id], 6
    mov byte [focus_mode], 3
    call draw_window
    mov si, m_task_f
    call reset_term_line
    ret
.snake:
    mov byte [app_id], 7
    mov byte [focus_mode], 4
    call init_snake
    call draw_window
    mov si, m_game_f
    call reset_term_line
    ret
.tetris:
    mov byte [app_id], 8
    mov byte [focus_mode], 5
    call init_tetris
    call draw_window
    mov si, m_game_f
    call reset_term_line
    ret
.gd:
    mov byte [app_id], 9
    mov byte [focus_mode], 6
    call init_gd
    call draw_window
    mov si, m_game_f
    call reset_term_line
    ret
.install:
    mov byte [app_id], 10
    mov byte [focus_mode], 7
    call init_installer
    call draw_window
    mov si, m_inst_f
    call reset_term_line
    ret
.sys:
    ; Подгружаем внешнюю программу sys.bin с диска (сектора 16..17 Головки 1) в 0x8C00
    xor ax, ax
    mov es, ax
    mov ah, 0x02
    mov al, 2
    mov ch, 0
    mov cl, 16
    mov dh, 1
    mov dl, [0x7C00 + 509]
    mov bx, 0x8C00
    int 0x13
    jc .sys_err

    call 0x0000:0x8C00      ; запуск внешней программы sys.bin
    call draw_window        ; перерисовка рабочего стола после выхода
    mov si, m_closed
    call reset_term_line
    ret
.sys_err:
    mov si, m_sys_err
    call reset_term_line
    ret
.abt:
    mov byte [app_id], 3
    mov byte [focus_mode], 0
    call draw_window
    mov si, m_ok
    call reset_term_line
    ret
.reb:
    jmp 0xFFFF:0x0000

draw_window:
    pusha
    mov ax, 0xB800
    mov es, ax
    xor di, di
    mov cx, 80 * 23
    mov ax, 0x0720
    rep stosw

    mov dh, 0
    mov dl, 56
    mov si, hdr_mt
    mov ah, 0x0B
    call vram_puts

    cmp byte [app_id], 0
    je .ret

    mov dh, 1
    mov dl, 5
    mov si, box_top
    mov ah, 0x1F
    call vram_puts

    mov dh, 2
.box_l:
    push dx
    mov dl, 5
    mov si, box_mid
    mov ah, 0x70
    call vram_puts
    pop dx
    inc dh
    cmp dh, 21
    jl .box_l

    mov dh, 21
    mov dl, 5
    mov si, box_bot
    mov ah, 0x70
    call vram_puts

    mov dh, 1
    mov dl, 68
    mov ah, 0x2F
    cmp byte [ru_mode], 1
    je .ind_ru
    mov si, ind_en
    jmp .ind_draw
.ind_ru:
    mov si, ind_ru
.ind_draw:
    call vram_puts

    cmp byte [app_id], 1
    je .w1
    cmp byte [app_id], 3
    je .w3
    cmp byte [app_id], 4
    je .w4
    cmp byte [app_id], 5
    je .w5
    cmp byte [app_id], 6
    je .w6
    cmp byte [app_id], 7
    je .w7
    cmp byte [app_id], 8
    je .w8
    cmp byte [app_id], 9
    je .w9
    jmp .w10

.w1:
    mov dh, 1
    mov dl, 8
    mov si, t_wel
    mov ah, 0x1E
    call vram_puts

    mov dh, 4
    mov dl, 52
    mov si, icon_1
    mov ah, 0x71
    call vram_puts
    mov dh, 5
    mov dl, 52
    mov si, icon_2
    mov ah, 0x71
    call vram_puts
    mov dh, 6
    mov dl, 52
    mov si, icon_3
    mov ah, 0x74
    call vram_puts
    mov dh, 7
    mov dl, 52
    mov si, icon_4
    mov ah, 0x72
    call vram_puts
    mov dh, 8
    mov dl, 52
    mov si, icon_5
    mov ah, 0x71
    call vram_puts

    mov dh, 4
    mov dl, 9
    mov si, w1_1
    mov ah, 0x70
    call vram_puts
    mov dh, 6
    mov dl, 9
    mov si, w1_2
    mov ah, 0x71
    call vram_puts
    mov dh, 8
    mov dl, 9
    mov si, w1_3
    mov ah, 0x70
    call vram_puts
    mov dh, 10
    mov dl, 9
    mov si, w1_4
    mov ah, 0x74
    call vram_puts
    jmp .ret

.w3:
    mov dh, 1
    mov dl, 8
    mov si, t_abt
    mov ah, 0x1E
    call vram_puts
    mov dh, 4
    mov dl, 9
    mov si, w3_1
    mov ah, 0x70
    call vram_puts
    mov dh, 6
    mov dl, 9
    mov si, w3_2
    mov ah, 0x74
    call vram_puts
    jmp .ret

.w4:
    mov dh, 1
    mov dl, 8
    mov si, t_not
    mov ah, 0x1E
    call vram_puts
    mov dh, 2
    mov dl, 8
    mov si, n_hint
    mov ah, 0x71
    call vram_puts
    mov si, note_buf
    xor cx, cx
.n_row_loop:
    push cx
    mov dh, cl
    add dh, 4
    mov dl, 8
    call vram_pos
    mov cx, 64
    mov ah, 0x70
.n_col_loop:
    lodsb
    stosw
    loop .n_col_loop
    pop cx
    inc cx
    cmp cx, 14
    jl .n_row_loop
    jmp .ret

.w5:
    mov dh, 1
    mov dl, 8
    mov si, t_calc
    mov ah, 0x1E
    call vram_puts
    mov dh, 3
    mov dl, 9
    mov si, c_hint
    mov ah, 0x71
    call vram_puts
    mov dh, 6
    mov dl, 12
    call vram_pos
    mov cx, 36
    mov ax, 0x0F20
    rep stosw
    mov dh, 6
    mov dl, 13
    mov si, c_lbl_in
    mov ah, 0x0B
    call vram_puts
    mov dh, 6
    mov dl, 21
    mov si, calc_in
    mov ah, 0x0F
    call vram_puts
    mov dh, 9
    mov dl, 12
    call vram_pos
    mov cx, 36
    mov ax, 0x0A20
    rep stosw
    mov dh, 9
    mov dl, 13
    mov si, c_lbl_res
    mov ah, 0x0E
    call vram_puts
    mov dh, 9
    mov dl, 21
    mov si, calc_res
    mov ah, 0x0A
    call vram_puts
    jmp .ret

.w6:
    mov dh, 1
    mov dl, 8
    mov si, t_task
    mov ah, 0x1E
    call vram_puts
    mov dh, 3
    mov dl, 9
    mov si, tk_hdr
    mov ah, 0x71
    call vram_puts
    mov dh, 5
    mov dl, 9
    mov si, tk_p0
    mov ah, 0x70
    call vram_puts
    mov dh, 7
    mov dl, 9
    mov si, tk_p1
    mov ah, 0x70
    call vram_puts
    mov dh, 10
    mov dl, 9
    mov si, tk_cnt_lbl
    mov ah, 0x70
    call vram_puts
    mov dh, 13
    mov dl, 9
    mov si, tk_hint
    mov ah, 0x74
    call vram_puts
    jmp .ret

.w7:
    mov dh, 1
    mov dl, 8
    mov si, t_snake
    mov ah, 0x1E
    call vram_puts
    mov dh, 3
    mov dl, 20
    mov si, g_score_lbl
    mov ah, 0x70
    call vram_puts
    mov dh, 3
    mov dl, 38
    mov si, snk_hint
    mov ah, 0x71
    call vram_puts
    call draw_snake_board
    jmp .ret

.w8:
    mov dh, 1
    mov dl, 8
    mov si, t_tetris
    mov ah, 0x1E
    call vram_puts
    mov dh, 4
    mov dl, 46
    mov si, g_score_lbl
    mov ah, 0x70
    call vram_puts
    mov dh, 9
    mov dl, 46
    mov si, tet_hint1
    mov ah, 0x71
    call vram_puts
    mov dh, 11
    mov dl, 46
    mov si, tet_hint2
    mov ah, 0x71
    call vram_puts
    call draw_tetris_board
    jmp .ret

.w9:
    mov dh, 1
    mov dl, 8
    mov si, t_gd
    mov ah, 0x1E
    call vram_puts
    mov dh, 4
    mov dl, 20
    mov si, g_score_lbl
    mov ah, 0x70
    call vram_puts
    mov dh, 4
    mov dl, 38
    mov si, gd_hint
    mov ah, 0x71
    call vram_puts
    call draw_gd_board
    jmp .ret

.w10:
    mov dh, 1
    mov dl, 8
    mov si, t_inst
    mov ah, 0x1E
    call vram_puts
    mov dh, 4
    mov dl, 9
    mov si, inst_hdr
    mov ah, 0x70
    call vram_puts

    mov dh, 7
    mov dl, 12
    mov si, inst_d0
    mov ah, 0x70
    cmp byte [inst_disk], 0x80
    jne .d0_ns
    mov ah, 0x1F
.d0_ns:
    call vram_puts

    mov dh, 9
    mov dl, 12
    mov si, inst_d1
    mov ah, 0x70
    cmp byte [inst_disk], 0x81
    jne .d1_ns
    mov ah, 0x1F
.d1_ns:
    call vram_puts

    mov dh, 11
    mov dl, 9
    mov si, inst_hint
    mov ah, 0x71
    call vram_puts

    mov dh, 13
    mov dl, 15
    mov si, bar_left
    mov ah, 0x70
    call vram_puts
    mov dh, 13
    mov dl, 52
    mov si, bar_right
    mov ah, 0x70
    call vram_puts

    mov dh, 16
    mov dl, 12
    cmp byte [inst_step], 0
    je .st_i0
    cmp byte [inst_step], 1
    je .st_i1
    cmp byte [inst_step], 2
    je .st_i2
    mov si, inst_err
    mov ah, 0x74
    jmp .st_ipr
.st_i0:
    mov si, inst_s0
    mov ah, 0x70
    jmp .st_ipr
.st_i1:
    mov si, inst_s1
    mov ah, 0x71
    jmp .st_ipr
.st_i2:
    mov si, inst_s2
    mov ah, 0x72
.st_ipr:
    call vram_puts

.ret:
    popa
    ret

; ==========================================
; ФУНКЦИИ ТЕРМИНАЛА И ВИДЕОПАМЯТИ
; ==========================================
init_term:
    pusha
    mov ax, 0xB800
    mov es, ax
    mov dh, 23
    mov dl, 0
    call vram_pos
    mov cx, 80
    mov ax, 0x0FCD
    rep stosw
    mov si, m_ready
    call reset_term_line
    popa
    ret

reset_term_line:
    pusha
    mov ax, 0xB800
    mov es, ax
    mov dh, 24
    mov dl, 0
    call vram_pos
    mov cx, 80
    mov ax, 0x0720
    rep stosw
    mov dh, 24
    mov dl, 32
    mov ah, 0x0E
    call vram_puts
    mov byte [t_col], 0
    mov byte [cmd_len], 0
    mov si, m_prmt
    call term_puts
    cmp byte [focus_mode], 1
    jne .done
    call sync_note_cursor
.done:
    popa
    ret

term_puts:
    lodsb
    test al, al
    jz .done
    call term_putc
    jmp term_puts
.done:
    ret

term_putc:
    call term_putc_stay
    cmp byte [t_col], 30
    jge .ok
    inc byte [t_col]
.ok:
    call sync_bios_cursor
    ret

term_putc_stay:
    pusha
    push ax
    mov bx, 0xB800
    mov es, bx
    mov dh, 24
    mov dl, [t_col]
    call vram_pos
    pop ax
    mov ah, 0x0A
    mov [es:di], ax
    call sync_bios_cursor
    popa
    ret

sync_bios_cursor:
    pusha
    mov ah, 0x02
    mov bh, 0
    mov dh, 24
    mov dl, [t_col]
    int 0x10
    popa
    ret

vram_puts:
    push ax
    mov bx, 0xB800
    mov es, bx
    call vram_pos
    pop ax
.l: lodsb
    test al, al
    jz .d
    stosw
    jmp .l
.d: ret

vram_pos:
    push bx
    xor ax, ax
    mov al, dh
    mov bx, 80
    mul bx
    xor bx, bx
    mov bl, dl
    add ax, bx
    shl ax, 1
    mov di, ax
    pop bx
    ret

streq:
.l: mov al, [si]
    mov bl, [di]
    cmp al, bl
    jne .no
    test al, al
    jz .yes
    inc si
    inc di
    jmp .l
.no: clc
    ret
.yes: stc
    ret

; ==========================================
; ДАННЫЕ ЯДРА comOS
; ==========================================
old_int08      dd 0
current_task   db 0
task0_sp       dw 0
task1_sp       dw 0
sys_ticks      dw 0
last_game_tick dw 0
bg_counter     dw 0
bg_paused      db 0
spinner_chars  db '|/-\'
bg_cnt_str     times 12 db 0
hdr_mt         db 'IRQ0 Thread: [ ]', 0

app_id         db 1
focus_mode     db 0
ru_mode        db 0

bar_left       db '[', 0
bar_right      db ']', 0

icon_1         db '  .------------.  ', 0
icon_2         db '  | [>] comOS  |  ', 0
icon_3         db '  |  ========  |  ', 0
icon_4         db '  |  [16-BIT]  |  ', 0
icon_5         db '  `------------`  ', 0

inst_disk      db 0x80
inst_step      db 0
t_inst         db ' [ comOS_Installer.app ] ', 0
inst_hdr       db 'Select target drive to install comOS 16-bit:', 0
inst_d0        db '  [1] Primary Hard Drive (Disk 0 / 0x80)    ', 0
inst_d1        db '  [2] Secondary Drive / USB (Disk 1 / 0x81) ', 0
inst_hint      db 'Press [1] or [2] to select | [ENTER] Install | [ESC] Exit', 0
inst_s0        db 'Status: Ready to install bootloader, kernel & sys.bin.', 0
inst_s1        db 'Status: Writing sectors to disk via INT 13h...', 0
inst_s2        db 'Status: Installed successfully! Reboot to boot from disk.', 0
inst_err       db 'Status: Disk write error (Drive not ready / protected).', 0

t_col          db 0
cmd_len        db 0
cmd_buf        times 32 db 0

note_r         db 0
note_c         db 0
note_buf       times 896 db ' '

calc_len       db 0
calc_in        times 32 db 0
calc_res       times 32 db 0
num1           dw 0
num2           dw 0
calc_op        db 0

game_sc_str    times 12 db 0
g_score_lbl    db 'Score:', 0
s_gameover     db ' GAME OVER! [R] Restart ', 0

snk_len        db 4
snk_dir        db 3
snk_dead       db 0
snk_score      dw 0
food_x         db 28
food_y         db 7
snk_x          times 64 db 0
snk_y          times 64 db 0

tet_px         db 4
tet_py         db 0
tet_rot        db 0
tet_type       db 0
tet_dead       db 0
tet_score      dw 0
tet_bx         times 4 db 0
tet_by         times 4 db 0
tet_grid       times 150 db 0

gd_py          db 9
gd_vy          db 0
gd_dead        db 0
gd_spawn       db 15
gd_score       dw 0
gd_track       times 50 db 0

ru_alpha       db 'aucyBanpowoJgTbTw3ukebrMu4HR'
ind_en         db '[EN]', 0
ind_ru         db '[RU]', 0

box_top        db 0xC9, 68 dup(0xCD), 0xBB, 0
box_mid        db 0xBA, 68 dup(' '), 0xBA, 0
box_bot        db 0xC8, 68 dup(0xCD), 0xBC, 0

t_wel          db ' [ Welcome to comOS ] ', 0
w1_1           db 'Welcome to comOS 16-bit Multitasking OS!', 0
w1_2           db 'Setup: install | Info: sysinfo (loads sys.bin)', 0
w1_3           db 'Games: snake, tetris, gd', 0
w1_4           db 'Apps : tasks, calc, notes, about, reboot', 0

t_abt          db ' [ About.app ] ', 0
w3_1           db 'comOS - Modular 16-bit Preemptive OS', 0
w3_2           db 'External Apps, Installer, Games, Calc & Notes', 0

t_not          db ' [ Notes.app ] ', 0
n_hint         db 'Type text | TAB: EN/RU | ESC: Terminal | "cls": Clear', 0

t_calc         db ' [ Calculator.app ] ', 0
c_hint         db 'Type expr (e.g. 25*4) | ENTER: = | C: Clear | ESC: Shell', 0
c_lbl_in       db 'Expr  :', 0
c_lbl_res      db 'Result:', 0
s_div0         db 'Error: Div by 0', 0

t_task         db ' [ TaskManager.app ] ', 0
tk_hdr         db 'PID   NAME              STATE       PRIORITY', 0
tk_p0          db '0     comOS_UI.sys      ACTIVE      NORMAL', 0
tk_p1          db '1     BgMonitor.sys     RUNNING     BACKGROUND', 0
tk_cnt_lbl     db 'Background CPU Ticks :', 0
tk_hint        db 'Press [P] to Pause/Resume Thread 1 | ESC: Terminal', 0

t_snake        db ' [ Snake.app ] ', 0
snk_hint       db 'WASD/Arrows: Move | R: Restart | ESC: Exit', 0

t_tetris       db ' [ Tetris.app ] ', 0
tet_hint1      db 'A/D: Move | W: Rot', 0
tet_hint2      db 'S: Drop | R: Reset', 0

t_gd           db ' [ GeometryDash.app ] ', 0
gd_hint        db 'SPACE/W/Up: Jump | R: Restart | ESC: Exit', 0

m_prmt         db 'comOS> ', 0
m_ready        db '[Type "help" for commands]', 0
m_help         db '[sysinfo|install|snake|tetris|gd|tasks|calc|notes]', 0
m_ok           db '[App launched]', 0
m_note_f       db '[Notes active - ESC for shell]', 0
m_calc_f       db '[Calc active - ESC for shell]', 0
m_task_f       db '[Tasks active - P:Pause ESC:Exit]', 0
m_game_f       db '[Game running - ESC for shell]', 0
m_inst_f       db '[Installer - 1/2:Disk ENTER:Install]', 0
m_sys_err      db '[Error loading sys.bin from disk]', 0
m_term_f       db '[Terminal active]', 0
m_closed       db '[Window closed]', 0
m_unk          db '[Unknown command]', 0

s_help         db 'help', 0
s_cls          db 'cls', 0
s_close        db 'close', 0
s_wel          db 'welcome', 0
s_notes        db 'notes', 0
s_calc         db 'calc', 0
s_tasks        db 'tasks', 0
s_snake        db 'snake', 0
s_tetris       db 'tetris', 0
s_gd           db 'gd', 0
s_install      db 'install', 0
s_sys          db 'sysinfo', 0
s_sys2         db 'sys', 0
s_abt          db 'about', 0
s_reb          db 'reboot', 0

; Дополняем ядро до 32 секторов (16384 байта: 17 секторов Head 0 + 15 секторов Head 1)
times 16384 - ($ - $$) db 0
