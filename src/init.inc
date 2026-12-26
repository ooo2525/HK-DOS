; ===== startup: vectors, PSP, load COMMAND.COM =====
init:   cli
        cld
        mov ax, cs
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, dskstack
        mov di, bss_start
        mov cx, bss_end - bss_start
        xor al, al
        rep stosb
        sti
        mov ax, 0x2400          ; A20 off so CALL 5 wraps like an 8088
        int 0x15
        int 0x11
        mov cl, 6
        shr al, cl
        and al, 3
        inc al
        cmp al, 2
        jbe .nd
        mov al, 2
.nd:    mov [ndrv], al
        xor ax, ax
        int 0x13
        xor ax, ax
        mov es, ax
        cli
        mov si, vectab
.v:     lodsw
        cmp ax, 0xFFFF
        je .vd
        mov di, ax
        lodsw
        stosw
        mov ax, cs
        stosw
        jmp .v
.vd:    mov byte [es:0xC0], 0xEA
        mov word [es:0xC1], call5
        mov [es:0xC3], cs
        sti
        mov si, m_banner
        call puts
        ; program segment right after the kernel's buffers
        int 0x12
        mov cl, 6
        shl ax, cl              ; top of memory in paragraphs
        mov dx, cs
        mov ax, bss_end
        add ax, 15
        mov cl, 4
        shr ax, cl
        add dx, ax
        mov cl, 6
        int 0x12
        shl ax, cl
        mov [comseg], dx
        call setpsp
        mov es, [comseg]
        mov di, 0x5C
        mov cx, 0xA4/2
        xor ax, ax
        rep stosw
        mov byte [es:0x81], 13
        cli                     ; DOS has its own stacks: use the PSP's
        mov ss, [comseg]
        mov sp, 0x100
        sti
        ; load it through our own API
        mov ds, [cs:comseg]
        mov dx, 0x100
        mov ah, 0x1A
        int 0x21
        mov cx, [6]
        push cs
        pop ds
        mov dx, comfcb
        mov ah, 0x0F
        int 0x21
        or al, al
        jnz .err
        mov word [comfcb+FCB_RSIZ], 1
        mov dx, comfcb
        mov ah, 0x27
        int 0x21
        jcxz .err
        cmp al, 1               ; must have reached end of file
        jne .err
        mov ds, [cs:comseg]
        mov dx, 0x80
        mov ah, 0x1A
        int 0x21
        mov ax, ds
        cli
        mov es, ax
        mov ss, ax
        mov sp, 0x5C
        sti
        xor bx, bx
        push bx
        push ax
        mov bh, 1
        push bx
        retf
.err:   push cs
        pop ds
        mov si, m_nocom
        call puts
.h:     hlt
        jmp .h
