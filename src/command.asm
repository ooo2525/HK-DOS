; HK-DOS COMMAND.COM - PC DOS 1.1 style command interpreter
; build: nasm -f bin command.asm -o COMMAND.COM
        cpu 8086
        org 0x100
BUFSIZE equ 0x4000
%macro DOS 1
        mov ah, %1
        int 0x21
%endmacro
%macro SAY 1
        mov dx, %1
        DOS 9
%endmacro

start:  mov sp, stack_top
        cld
        mov ax, [2]
        mov [memtop], ax
        mov ax, cs
        add ax, (resident_end - start + 0x100 + 15) / 16
        mov [loadseg], ax
                                ; remember INT 20h (no AH=35h in 1.x)
        xor ax, ax
        mov es, ax
        mov ax, [es:0x80]
        mov [old20], ax
        mov ax, [es:0x82]
        mov [old20+2], ax
        push cs
        pop es
        mov dx, back
        mov ax, 0x2522
        int 0x21
        mov dx, ctrlc
        mov ax, 0x2523
        int 0x21
        mov dx, crit
        mov ax, 0x2524
        int 0x21
        mov dx, tsr
        mov ax, 0x2527
        int 0x21
        mov si, autoexec        ; AUTOEXEC.BAT replaces the date prompt
        mov di, batfcb
        mov cx, 12
        rep movsb
        mov dx, batfcb
        DOS 0x0F
        or al, al
        jnz .date
        mov byte [batch], 1
        jmp short .hello
.date:  call showdate          ; no AUTOEXEC.BAT: ask date and time
        call askdate
        call showtime
        call asktime
.hello: SAY m_banner
        jmp main

; --- return points and handlers ---------------------------------
back:   cli                     ; INT 22h: a program has ended
        mov ax, cs
        mov ss, ax
        mov sp, stack_top
        sti
        jmp main

ctrlc:  cli                     ; INT 23h
        mov ax, cs
        mov ss, ax
        mov sp, stack_top
        sti
        mov ds, ax
        mov es, ax
        cld
        DOS 0x0D
        cmp byte [batch], 0
        je main
.ask:   SAY m_term
        DOS 1
        and al, 0xDF
        cmp al, 'N'
        je main
        cmp al, 'Y'
        jne .ask
        mov byte [batch], 0
        jmp main

crit:   push ds                 ; INT 24h: only functions 1-12 allowed
        push bx
        push dx
        push ax
        push cs
        pop ds
        SAY m_crlf
        mov dx, m_wp
        or di, di
        jz .m
        mov dx, m_disk
.m:     DOS 9
        pop ax
        push ax
        mov dx, m_read
        test ah, 1
        jz .rw
        mov dx, m_write
.rw:    push ax
        DOS 9
        pop ax
        add al, 'A'
        mov dl, al
        DOS 2
.ask:   SAY m_abort
        DOS 1
        and al, 0xDF
        mov dl, 2
        cmp al, 'A'
        je .done
        mov dl, 1
        cmp al, 'R'
        je .done
        mov dl, 0
        cmp al, 'I'
        jne .ask
.done:  mov bl, dl
        SAY m_crlf
        pop ax
        mov al, bl
        pop dx
        pop bx
        pop ds
        iret

tsr:    push bp                 ; INT 27h: DX = first free offset in CS
        mov bp, sp
        push ax
        push cx
        mov ax, dx
        add ax, 15
        rcr ax, 1
        mov cl, 3
        shr ax, cl
        add ax, [bp+4]
        mov [cs:loadseg], ax
        pop cx
        pop ax
        pop bp
        jmp far [cs:old20]      ; end it, keeping the memory

; --- main loop ---------------------------------------------------
main:   push cs
        pop ds
        push cs
        pop es
        cld
        mov dx, dtabuf
        DOS 0x1A
        cmp byte [batch], 0
        je .kbd
        call batline
        jc main
        jmp .run
.kbd:   call prompt
        mov dx, inbuf
        DOS 0x0A
        SAY m_crlf
        xor bx, bx
        mov bl, [inbuf+1]
        mov si, inbuf+2
        mov di, line
        mov cx, bx
        rep movsb
        mov byte [di], 13
.run:   call execute
        jmp main

prompt: SAY m_crlf
        DOS 0x19
        add al, 'A'
        mov dl, al
        DOS 2
        mov dl, '>'
        DOS 2
        ret

execute:
        mov si, line
        call skip
        cmp byte [si], 13
        je .ret
        mov byte [hasdrv], 0
        cmp byte [si+1], ':'
        jne .p
        mov byte [hasdrv], 1
.p:     mov di, execfcb
        mov ax, 0x2901
        int 0x21
        cmp al, 0xFF
        je baddrive
        mov [tailptr], si
        cmp byte [execfcb+1], ' '
        jne .named
        cmp byte [hasdrv], 0    ; "B:" changes the drive
        je badcmd
        mov dl, [execfcb]
        dec dl
        DOS 0x0E
.ret:   ret
.named: cmp byte [hasdrv], 0
        jne external
        cmp byte [execfcb+9], ' '
        jne external
        mov bx, cmdtab
.t:     mov si, bx
        mov di, execfcb+1
        mov cx, 8
        repe cmpsb
        je .hit
        add bx, 10
        cmp bx, cmdtab_end
        jb .t
        jmp external
.hit:   call parseargs
        jmp [bx+8]

badcmd: SAY m_bad
        ret
baddrive:
        SAY m_drive
        ret
notfound:
        SAY m_nf
        ret

skip:   cmp byte [si], ' '
        je .n
        cmp byte [si], 9
        je .n
        ret
.n:     inc si
        jmp skip

; parse the two arguments into fcb1/fcb2; AL of each kept in ok1/ok2
parseargs:
        mov si, [tailptr]
        mov di, fcb1
        mov ax, 0x2901
        int 0x21
        mov [ok1], al
        ; step over switches or junk up to the next blank
.j:     cmp byte [si], ' '
        je .s
        cmp byte [si], 9
        je .s
        cmp byte [si], 13
        je .s
        inc si
        jmp .j
.s:     mov di, fcb2
        mov ax, 0x2901
        int 0x21
        mov [ok2], al
        ret

; --- internal commands -------------------------------------------
c_rem:  ret
c_pause:
        SAY m_pause
        mov ax, 0x0C08
        int 0x21
        SAY m_crlf
        ret

c_dir:  mov si, [tailptr]       ; take the switches out of the line
        mov di, argbuf
        mov byte [wide], 0
        mov byte [paged], 0
.sw:    lodsb
        cmp al, '/'
        jne .keep
        lodsb
        and al, 0xDF
        cmp al, 'W'
        jne .np
        mov byte [wide], 1
        mov al, ' '
        jmp short .keep
.np:    cmp al, 'P'
        jne .badsw
        mov byte [paged], 1
        mov al, ' '
.keep:  stosb
        cmp al, 13
        jne .sw
        mov word [tailptr], argbuf
        call parseargs
        cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        jne .n
        mov di, fcb1+1
        mov cx, 8
        mov al, '?'
        rep stosb
.n:     cmp byte [fcb1+9], ' '
        jne .e
        mov di, fcb1+9
        mov cx, 3
        mov al, '?'
        rep stosb
.e:     mov word [count], 0
        mov byte [column], 0
        mov byte [rows], 23
        mov dx, fcb1
        DOS 0x11
.l:     or al, al
        jnz .end
        inc word [count]
        mov si, dtabuf+1
        mov cx, 8
        call putn
        call space
        mov cx, 3
        call putn
        cmp byte [wide], 0
        je .long
        inc byte [column]
        cmp byte [column], 5
        jae .nl
        mov dl, 9
        DOS 2
        jmp .nx
.long:  mov ax, [dtabuf+29]
        mov dx, [dtabuf+31]
        call putnum
        mov bx, [dtabuf+25]     ; date
        or bx, bx
        jz .nl
        call space
        call space
        mov ax, bx
        mov cl, 5
        shr ax, cl
        and ax, 15
        call twosp
        call dash
        mov ax, bx
        and ax, 31
        call two
        call dash
        mov ax, bx
        mov cl, 9
        shr ax, cl
        add ax, 80
        mov cl, 100
        div cl
        mov al, ah
        xor ah, ah
        call two
        mov bx, [dtabuf+23]     ; time
        or bx, bx
        jz .nl
        call space
        call space
        mov ax, bx
        mov cl, 11
        shr ax, cl              ; hour
        mov bp, 'a'
        cmp al, 12
        jb .am
        mov bp, 'p'
        sub al, 12
.am:    or al, al
        jnz .h
        mov al, 12
.h:     call twosp
        mov dl, ':'
        DOS 2
        mov ax, bx
        mov cl, 5
        shr ax, cl
        and ax, 63
        call two
        mov dx, bp
        DOS 2
.nl:    SAY m_crlf
        mov byte [column], 0
        cmp byte [paged], 0
        je .nx
        dec byte [rows]
        jnz .nx
        mov byte [rows], 23
        call c_pause
.nx:    mov dx, fcb1
        DOS 0x12
        jmp .l
.end:   cmp word [count], 0
        je notfound
        cmp byte [column], 0
        je .f
        SAY m_crlf
.f:     mov ax, [count]
        xor dx, dx
        call putnum
        SAY m_files
        ret
.badsw: SAY m_switch
        ret

twosp:  xor ah, ah
        cmp al, 10              ; AL < 100, leading blank
        jae two
        push ax
        call space
        pop ax
        add al, '0'
        mov dl, al
        DOS 2
        ret
putn:   lodsb
        mov dl, al
        DOS 2
        loop putn
        ret
space:  mov dl, ' '
        DOS 2
        ret
dash:   mov dl, '-'
        DOS 2
        ret
two:    mov cl, 10              ; AX < 100 as two digits
        div cl
        add ax, '00'
        push ax
        mov dl, al
        DOS 2
        pop dx
        mov dl, dh
        DOS 2
        ret
; DX:AX right aligned in 9 columns
putnum: mov di, numend
        mov cx, 10
.d:     mov bx, ax
        mov ax, dx
        xor dx, dx
        div cx
        mov bp, ax
        mov ax, bx
        div cx
        add dl, '0'
        dec di
        mov [di], dl
        mov dx, bp
        mov bx, ax
        or bx, dx
        jnz .d
.pad:   cmp di, numend-9
        jbe .out
        dec di
        mov byte [di], ' '
        jmp .pad
.out:   mov dl, [di]
        DOS 2
        inc di
        cmp di, numend
        jb .out
        ret

c_erase:
        cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        je .inv
        mov si, fcb1+1
        mov cx, 11
.q:     lodsb
        cmp al, '?'
        jne .go
        loop .q
.ask:   SAY m_sure
        DOS 1
        and al, 0xDF
        push ax
        SAY m_crlf
        pop ax
        cmp al, 'N'
        je .r
        cmp al, 'Y'
        jne .ask
.go:    mov dx, fcb1
        DOS 0x13
        or al, al
        jnz notfound
.r:     ret
.inv:   SAY m_param
        ret

c_rename:
        cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        je c_erase.inv
        cmp byte [fcb2+1], ' '
        je c_erase.inv
        mov si, fcb2+1
        mov di, fcb1+17
        mov cx, 11
        rep movsb
        mov dx, fcb1
        DOS 0x17
        or al, al
        jz .r
        SAY m_ren
.r:     ret

c_type: cmp byte [ok1], 0
        jne .bad
        mov dx, fcb1
        DOS 0x0F
        or al, al
        jnz notfound
        mov word [fcb1+14], 1
        xor ax, ax
        mov [fcb1+33], ax
        mov [fcb1+35], ax
.l:     mov dx, buffer
        DOS 0x1A
        mov cx, 512
        mov dx, fcb1
        DOS 0x27
        jcxz .r
        mov si, buffer
.c:     lodsb
        cmp al, 0x1A
        je .r
        mov dl, al
        DOS 2
        loop .c
        jmp .l
.r:     ret
.bad:   SAY m_param
        ret

; COPY [/A|/B] source[+source...] [destination] [/V]
; table entry: drive, 11 name bytes, mode (0 default 1 /A 2 /B), '+' flag
ENT     equ 16
MAXENT  equ 8
E_MODE  equ 12
E_PLUS  equ 13
c_copy: mov si, [tailptr]
        xor ax, ax
        mov [nent], al
        mov [mode], al
        mov [plus], al
        mov [vflag], al
        mov [anyplus], al
        mov [count], ax
        mov [copyerr], al
.tok:   lodsb
        cmp al, 13
        je .parsed
        cmp al, ' '
        jbe .tok
        cmp al, ','
        je .tok
        cmp al, ';'
        je .tok
        cmp al, '+'
        jne .nplus
        mov byte [plus], 1
        mov byte [anyplus], 1
        jmp .tok
.nplus: cmp al, '/'
        jne .name
        lodsb
        and al, 0xDF
        cmp al, 'V'
        jne .nv
        mov byte [vflag], 1
        jmp .tok
.nv:    mov ah, 1
        cmp al, 'A'
        je .setm
        mov ah, 2
        cmp al, 'B'
        je .setm
        SAY m_switch
        ret
.setm:  mov [mode], ah
        cmp byte [nent], 0      ; a switch also covers the file before it
        je .tok
        mov al, [nent]
        dec al
        call entry_di
        mov [di+E_MODE], ah
        jmp .tok
.name:  dec si
        cmp byte [nent], MAXENT
        jae c_erase.inv
        mov al, [nent]
        call entry_di
        push di
        mov ax, 0x2901
        int 0x21
        pop di
        cmp al, 0xFF
        je baddrive
        cmp byte [di+1], ' '    ; "B:" alone means *.*
        jne .has
        push di
        inc di
        mov cx, 11
        mov al, '?'
        rep stosb
        pop di
.has:   mov al, [mode]
        mov [di+E_MODE], al
        mov al, [plus]
        mov [di+E_PLUS], al
        mov byte [plus], 0
        inc byte [nent]
.junk:  mov al, [si]
        cmp al, 13
        je .tok
        cmp al, ' '
        jbe .tok
        cmp al, '+'
        je .tok
        cmp al, '/'
        je .tok
        cmp al, ','
        je .tok
        inc si
        jmp .junk
.parsed:
        cmp byte [nent], 0
        je .missing
        ; the destination is a last entry that no '+' joined
        mov al, [nent]
        mov [nsrc], al
        mov byte [hasdst], 0
        cmp al, 2
        jb .shape
        dec al
        call entry_di
        cmp byte [di+E_PLUS], 0
        jne .shape
        mov [nsrc], al
        mov byte [hasdst], 1
        mov si, di
        mov di, dstpat
        mov cx, ENT
        rep movsb
.shape: mov al, 1               ; everything after the first needs '+'
.chk:   cmp al, [nsrc]
        jae .ok
        push ax
        call entry_di
        cmp byte [di+E_PLUS], 0
        pop ax
        je c_erase.inv
        inc al
        jmp .chk
.ok:    cmp byte [hasdst], 0
        jne .hd
        mov di, dstpat          ; none given: *.* on the current drive
        xor al, al
        stosb
        mov al, '?'
        mov cx, 11
        rep stosb
        mov al, [mode]
        stosb
        cmp byte [anyplus], 0   ; "a+b" appends to the first source
        je .hd
        mov si, ents
        mov di, dstpat
        mov cx, ENT
        rep movsb
.hd:    ; concatenate?
        mov al, [anyplus]
        mov si, ents+1
        call isambig
        mov ah, al              ; AH = first source ambiguous
        mov al, [anyplus]
        or al, al
        jnz .conc
        or ah, ah
        jz .conc                ; no
        mov si, dstpat+1
        push ax
        call isambig
        mov bl, al
        pop ax
        xor al, al
        or bl, bl
        jnz .conc
        mov al, 1
.conc:  mov [concat], al
        cmp byte [vflag], 0
        je .go
        mov ax, 0x2E01
        int 0x21
.go:    mov byte [dstopen], 0
        cmp byte [concat], 0
        je .each
        mov si, dstpat+1
        call isambig
        or al, al
        jnz .each
        ; one destination: every match of every source, in order
        mov byte [idx], 0
.all:   mov al, [idx]
        call spec_from_entry
        mov word [visit], visit_one
        call foreach
        inc byte [idx]
        mov al, [idx]
        cmp al, [nsrc]
        jb .all
        jmp short .end
.each:  mov al, 0
        call spec_from_entry
        mov word [visit], per_match
        call foreach
.end:
        cmp byte [dstopen], 0
        je .total
        call finish
.total: mov ax, 0x2E00
        int 0x21
        cmp word [count], 0
        jne .t
        cmp byte [copyerr], 0
        je notfound
.t:     mov ax, [count]
        xor dx, dx
        call putnum
        SAY m_copied
        ret
.missing:
        SAY m_missing
        ret

; AL = entry number -> DI
entry_di:
        push ax
        push cx
        mov cl, 4
        xor ah, ah
        shl ax, cl
        add ax, ents
        mov di, ax
        pop cx
        pop ax
        ret
; AL=1 if the 11 bytes at SI contain '?'
isambig:
        mov cx, 11
.l:     lodsb
        cmp al, '?'
        je .y
        loop .l
        mov al, 0
        ret
.y:     mov al, 1
        ret

; call [visit] with srcfcb opened, for every match of specfcb
foreach:
        mov si, specfcb         ; devices are not in the directory
        mov di, srcfcb
        mov cx, 12
        rep movsb
        mov dx, srcfcb
        DOS 0x0F
        or al, al
        jnz .s
        test byte [srcfcb+24], 0x80
        jz .s
        jmp [visit]
.s:     mov dx, dtabuf
        DOS 0x1A
        mov dx, specfcb
        DOS 0x11
.l:     or al, al
        jnz .r
        mov al, [dtabuf]
        mov [srcfcb], al
        mov si, dtabuf+1
        mov di, srcfcb+1
        mov cx, 11
        rep movsb
        mov dx, srcfcb
        DOS 0x0F
        or al, al
        jnz .r
        call [visit]
        jc .r
        mov dx, dtabuf
        DOS 0x1A
        mov dx, specfcb
        DOS 0x12
        jmp .l
.r:     ret

; DI = FCB, SI = pattern entry: '?' taken from the current first match
buildfcb:
        mov al, [si]
        or al, al
        jnz .d
        DOS 0x19
        inc al
.d:     stosb
        inc si
        xor bx, bx
.n:     lodsb
        cmp al, '?'
        jne .s
        mov al, [first+1+bx]
.s:     stosb
        inc bx
        cmp bx, 11
        jb .n
        ret

; one match of the first source
per_match:
        mov si, srcfcb
        mov di, first
        mov cx, 12
        rep movsb
        cmp byte [concat], 0
        je .single
        ; "*.lst+*.ref *.prn": one destination per first match
        mov al, [ents+E_MODE]
        call append
        jc .stop
        mov byte [idx], 1
.m:     mov al, [idx]
        cmp al, [nsrc]
        jae .mdone
        call entry_di
        mov al, [di+E_MODE]
        mov [curmode], al
        call open_extra
        inc byte [idx]
        jmp .m
.mdone: jmp short .close
.single:
        mov al, [ents+E_MODE]
        call append
        jc .stop
.close: cmp byte [dstopen], 0
        je .cont
        call finish
.cont:  clc
        ret
.stop:  stc
        ret

; entry AL becomes the search pattern and the current mode
spec_from_entry:
        call entry_di
        mov al, [di+E_MODE]
        mov [curmode], al
        mov si, di
        mov di, specfcb
        mov cx, 12
        rep movsb
        ret
visit_one:
        mov al, [curmode]
        jmp append

; append the file named by entry [idx], '?' filled from the first match
open_extra:
        mov al, [idx]
        call entry_di
        mov si, di
        mov di, srcfcb
        call buildfcb
        mov dx, srcfcb
        DOS 0x0F
        or al, al
        jnz .r
        mov al, [curmode]
        call append
.r:     ret
; ASCII if /A, or no switch while concatenating
isascii:                        ; AL = mode -> ZF=0 for ASCII
        cmp al, 1
        je .y
        cmp al, 2
        je .n
        cmp byte [concat], 0
        jne .y
.n:     xor al, al
        ret
.y:     or al, 1
        ret

; append the open srcfcb (mode AL) to the destination. CF=1 give up
append: call isascii
        mov al, 0
        jz .m
        mov al, 1
.m:     test byte [srcfcb+24], 0x80
        jz .m2
        mov al, 1               ; a device always ends at ^Z
.m2:    mov [srcasc], al
        mov byte [selfsrc], 0
        cmp byte [dstopen], 0
        jne .have
        ; open the destination now that there is something to copy
        mov si, dstpat
        mov di, dstfcb
        call buildfcb
        mov dx, dstfcb
        DOS 0x0F
        mov [existed], al       ; 0 = it was there
        call isself
        jne .create
        cmp byte [concat], 0
        je .self
        ; the first source is the destination: append in place
        mov byte [dstopen], 1
        call rewind_dst
        call find_end
        clc
        ret
.create:
        mov dx, dstfcb
        DOS 0x16
        or al, al
        jnz .fail
        mov byte [dstopen], 1
        call rewind_dst
        jmp short .copy
.have:  call isself
        jne .copy
        cmp byte [existed], 0
        jne .skip               ; our own new file showing up in *.*
        SAY m_lost
.skip:  clc
        ret
.self:  SAY m_self
        mov byte [copyerr], 1
        clc
        ret
.fail:  SAY m_create
        mov byte [copyerr], 1
        stc
        ret
.copy:  mov ax, [srcfcb+20]
        mov [sdate], ax
        mov ax, [srcfcb+22]
        mov [stime], ax
        mov al, [srcfcb+24]
        mov [sdev], al
        mov word [srcfcb+14], 1
        xor ax, ax
        mov [srcfcb+33], ax
        mov [srcfcb+35], ax
.l:     mov dx, buffer
        DOS 0x1A
        mov cx, BUFSIZE
        mov dx, srcfcb
        DOS 0x27
        jcxz .ok
        mov byte [last], 0
        cmp byte [srcasc], 0
        je .w
        mov di, buffer          ; ASCII: stop before ^Z
        mov bx, cx
        mov al, 0x1A
        repne scasb
        jne .nz
        mov byte [last], 1
        sub bx, cx
        dec bx
        mov cx, bx
        jcxz .ok
        jmp short .w
.nz:    mov cx, bx
.w:     mov dx, dstfcb
        DOS 0x28
        or al, al
        jnz .full
        cmp byte [last], 0
        je .l
.ok:    clc
        ret
.full:  SAY m_space
        mov dx, dstfcb
        DOS 0x10
        mov dx, dstfcb
        DOS 0x13
        mov byte [dstopen], 0
        mov byte [copyerr], 1
        stc
        ret

isself: test byte [srcfcb+24], 0x80
        jnz .no
        mov si, srcfcb
        mov di, dstfcb
        mov cx, 12
        repe cmpsb
        ret
.no:    or sp, sp
        ret
rewind_dst:
        mov word [dstfcb+14], 1
        xor ax, ax
        mov [dstfcb+33], ax
        mov [dstfcb+35], ax
        ret
; put the write position at the end of the data already in dstfcb
find_end:
        cmp byte [srcasc], 0
        jne .scan
        mov ax, [dstfcb+16]
        mov [dstfcb+33], ax
        mov ax, [dstfcb+18]
        mov [dstfcb+35], ax
        ret
.scan:  mov dx, buffer
        DOS 0x1A
        mov cx, BUFSIZE
        mov dx, dstfcb
        DOS 0x27
        jcxz .r
        mov di, buffer
        mov bx, cx
        mov al, 0x1A
        repne scasb
        jne .scan
        inc cx                  ; bytes from the ^Z to the end of this block
        sub [dstfcb+33], cx
        sbb word [dstfcb+35], 0
        mov dx, dstfcb          ; cut the file there
        xor cx, cx
        DOS 0x28
.r:     ret

; close the destination
finish: mov al, [dstpat+E_MODE]
        call isascii
        jz .nz
        mov dx, onechar
        DOS 0x1A
        mov byte [onechar], 0x1A
        mov cx, 1
        mov dx, dstfcb
        DOS 0x28
.nz:    cmp byte [concat], 0
        jne .c
        test byte [sdev], 0x80
        jnz .c
        mov ax, [sdate]         ; a plain copy keeps date and time
        mov [dstfcb+20], ax
        mov ax, [stime]
        mov [dstfcb+22], ax
.c:     mov dx, dstfcb
        DOS 0x10
        mov byte [dstopen], 0
        inc word [count]
        ret

; --- batch files --------------------------------------------------
; next line into 'line' with %n replaced; CF=1 nothing to run
batline:
        mov dx, batfcb
        DOS 0x0F
        or al, al
        jnz .end
        mov word [batfcb+14], 1
        mov ax, [batpos]
        mov [batfcb+33], ax
        mov word [batfcb+35], 0
        mov di, line
.l:     call batchar
        jc .eof
        cmp al, 10
        je .l
        cmp al, 13
        je .got
        cmp al, '%'
        jne .put
        call batchar
        jc .eof
        cmp al, '%'
        je .put
        sub al, '0'
        cmp al, 9
        ja .l
        call param
        jmp .l
.put:   cmp di, line+127
        jae .l
        stosb
        jmp .l
.eof:   mov byte [batch], 0
        cmp di, line
        je .none
.got:   mov al, 13
        stosb
        call prompt             ; echo the command
        mov si, line
.e:     lodsb
        cmp al, 13
        je .done
        mov dl, al
        DOS 2
        jmp .e
.done:  SAY m_crlf
        mov dx, dtabuf
        DOS 0x1A
        clc
        ret
.end:   mov byte [batch], 0
.none:  stc
        ret
; one character of the batch file, CF=1 at its end
batchar:
        mov dx, onechar
        DOS 0x1A
        mov cx, 1
        mov dx, batfcb
        DOS 0x27
        jcxz .e
        mov ax, [batfcb+33]
        mov [batpos], ax
        mov al, [onechar]
        cmp al, 0x1A
        je .e
        clc
        ret
.e:     stc
        ret
; append batch parameter AL (0-9) to DI
param:  mov cl, al
        mov si, batargs
        call skip
.f:     cmp byte [si], 13
        je .r
        or cl, cl
        jz .c
.w:     lodsb
        cmp al, 13
        je .r
        cmp al, ' '
        ja .w
        dec si
        call skip
        dec cl
        jmp .f
.c:     lodsb
        cmp al, ' '
        jbe .r
        cmp di, line+127
        jae .r
        stosb
        jmp .c
.r:     ret

; --- external programs --------------------------------------------
external:
        mov dx, execfcb
        cmp byte [execfcb+9], ' '
        jne .one
        mov si, exts
.try:   mov di, execfcb+9
        mov cx, 3
        rep movsb
        push si
        DOS 0x0F
        pop si
        or al, al
        jz found
        cmp si, exts_end
        jb .try
        jmp badcmd
.one:   DOS 0x0F
        or al, al
        jnz badcmd
found:  cmp byte [execfcb+24], 0x80
        jae badcmd              ; a device name
        cmp word [execfcb+9], 'BA'
        jne .notbat
        cmp byte [execfcb+11], 'T'
        jne .notbat
        mov si, execfcb
        mov di, batfcb
        mov cx, 12
        rep movsb
        mov si, line            ; %0.. come from this command line
        mov di, batargs
        mov cx, 128
        rep movsb
        mov byte [batch], 1
        mov word [batpos], 0
        ret
.notbat:
        cmp word [execfcb+9], 'CO'
        jne .x
        cmp byte [execfcb+11], 'M'
        je load
.x:     cmp word [execfcb+9], 'EX'
        jne badcmd
        cmp byte [execfcb+11], 'E'
        jne badcmd

load:   call parseargs
        mov ax, [memtop]
        sub ax, [loadseg]
        jbe toobig
        cmp ax, 0x200
        jb toobig
        mov [avail], ax
        mov dx, [loadseg]
        DOS 0x26
        mov es, [loadseg]
        mov si, fcb1
        mov di, 0x5C
        mov cx, 16
        rep movsb
        mov si, fcb2
        mov di, 0x6C
        mov cx, 16
        rep movsb
        mov si, [tailptr]       ; command tail
        mov di, 0x81
        xor bl, bl
.tl:    lodsb
        stosb
        cmp al, 13
        je .te
        inc bl
        cmp bl, 126
        jb .tl
        mov al, 13
        stosb
.te:    mov [es:0x80], bl
        mov word [execfcb+14], 1
        xor ax, ax
        mov [execfcb+33], ax
        mov [execfcb+35], ax
        cmp word [execfcb+9], 'EX'
        je loadexe
        ; .COM: everything goes to loadseg:100h
        mov ax, [avail]
        cmp ax, 0x1000
        jbe .sz
        mov ax, 0x1000
.sz:    mov cl, 4
        shl ax, cl              ; 0 means 64K
        mov [sp0], ax
        sub ax, 0x200
        mov [room], ax
        push ds
        mov dx, 0x100
        mov ds, [loadseg]
        DOS 0x1A
        pop ds
        mov cx, [room]
        mov dx, execfcb
        DOS 0x27
        cmp cx, [room]
        jae toobig
        call ready
        mov ax, [loadseg]
        mov bx, [sp0]
        sub bx, 2
        mov dx, [argax]
        cli
        mov ss, ax
        mov sp, bx
        sti
        xor bx, bx
        push bx                 ; RET goes to PSP:0 (INT 20h)
        push ax
        mov bh, 1
        push bx
        mov ds, ax
        mov es, ax
        mov ax, dx
        retf
toobig: push cs
        pop ds
        SAY m_big
        ret

; set the program's DTA and work out AL/AH (bad drive flags)
ready:  push ds
        mov dx, 0x80
        mov ds, [loadseg]
        DOS 0x1A
        pop ds
        mov al, [ok1]
        mov ah, [ok2]
        cmp al, 0xFF
        je .a
        xor al, al
.a:     cmp ah, 0xFF
        je .b
        xor ah, ah
.b:     mov [argax], ax
        ret

loadexe:
        mov dx, buffer
        DOS 0x1A
        mov cx, 28
        mov dx, execfcb
        DOS 0x27
        cmp cx, 28
        jne .exebad
        cmp word [buffer], 0x5A4D
        je .mz
.exebad: SAY m_exebad
        ret
.mz:
        mov ax, [buffer+4]      ; pages -> paragraphs of load image
        mov cl, 5
        shl ax, cl
        sub ax, [buffer+8]
        mov bx, [buffer+2]
        or bx, bx
        jz .full
        sub ax, 32
        add bx, 15
        mov cl, 4
        shr bx, cl
        add ax, bx
.full:  mov [imgpar], ax
        add ax, [buffer+10]     ; minimum extra memory
        jc toobig
        add ax, 0x10
        jc toobig
        cmp ax, [avail]
        ja toobig
        mov ax, [loadseg]
        add ax, 0x10
        mov [startseg], ax
        mov [dest], ax
        mov ax, [buffer+8]
        mov bx, 16
        mul bx
        mov [execfcb+33], ax
        mov [execfcb+35], dx
.rd:    mov cx, [imgpar]
        jcxz .rel
        cmp cx, 0x800
        jbe .n
        mov cx, 0x800
.n:     sub [imgpar], cx
        mov ax, cx
        add ax, [dest]
        push ax
        mov bx, cx
        push ds
        xor dx, dx
        mov ds, [dest]
        DOS 0x1A
        pop ds
        mov cl, 4
        shl bx, cl
        mov cx, bx
        mov dx, execfcb
        DOS 0x27
        pop word [dest]
        jmp .rd
.rel:   mov ax, [buffer+24]
        mov [execfcb+33], ax
        mov word [execfcb+35], 0
        mov dx, onechar
        DOS 0x1A
        mov bx, [buffer+6]
.r:     or bx, bx
        jz .go
        mov cx, 4
        mov dx, execfcb
        DOS 0x27
        mov di, [onechar]
        mov ax, [onechar+2]
        add ax, [startseg]
        mov es, ax
        mov ax, [startseg]
        add [es:di], ax
        dec bx
        jmp .r
.go:    call ready
        mov ax, [startseg]
        mov bx, ax
        add ax, [buffer+14]     ; SS
        add bx, [buffer+22]     ; CS
        mov [entry+2], bx
        mov bx, [buffer+20]
        mov [entry], bx
        mov bx, [buffer+16]     ; SP
        mov dx, [argax]
        mov es, [loadseg]
        cli
        mov ss, ax
        mov sp, bx
        sti
        mov ax, dx
        push es
        pop ds
        jmp far [cs:entry]

; --- DATE / TIME ---------------------------------------------------
c_date: mov si, [tailptr]
        call skip
        cmp byte [si], 13
        je .ask
        call setdate_si
        jnc .r
        SAY m_baddate
        jmp askdate
.ask:   call showdate
        jmp askdate
.r:     ret
c_time: mov si, [tailptr]
        call skip
        cmp byte [si], 13
        je .ask
        call settime_si
        jnc .r
        SAY m_badtime
        jmp asktime
.ask:   call showtime
        jmp asktime
.r:     ret

showdate:
        SAY m_curdate
        DOS 0x2A
        mov [year], cx
        mov [md], dx
        mov bl, al              ; weekday
        xor bh, bh
        mov si, bx
        add si, bx
        add si, bx
        add si, weekdays
        mov cx, 3
        call putn
        call space
        mov al, [md+1]
        call twosp
        call dash
        mov al, [md]
        xor ah, ah
        call two
        call dash
        mov ax, [year]
        mov cl, 100
        div cl
        push ax
        xor ah, ah
        call two
        pop ax
        mov al, ah
        xor ah, ah
        call two
        ret
askdate:
.again: SAY m_newdate
        call readarg
        cmp byte [si], 13
        je .r                   ; Enter keeps the date
        call setdate_si
        jnc .r
        SAY m_baddate
        jmp .again
.r:     ret
showtime:
        SAY m_curtime
        DOS 0x2C
        mov [hm], cx
        mov [md], dx
        mov al, ch
        call twosp
        mov dl, ':'
        DOS 2
        mov al, [hm]
        xor ah, ah
        call two
        mov dl, ':'
        DOS 2
        mov al, [md+1]
        xor ah, ah
        call two
        mov dl, '.'
        DOS 2
        mov al, [md]
        xor ah, ah
        jmp two
asktime:
.again: SAY m_newtime
        call readarg
        cmp byte [si], 13
        je .r
        call settime_si
        jnc .r
        SAY m_badtime
        jmp .again
.r:     ret
; read a line, SI = first non-blank
readarg:
        mov dx, inbuf
        DOS 0x0A
        SAY m_crlf
        mov si, inbuf+2
        jmp skip

; set the date from "m-d-y" at SI. CF=1 invalid
setdate_si:
        call number
        jc .bad
        cmp ax, 255
        ja .bad
        mov dh, al
        call sep
        jc .bad
        call number
        jc .bad
        cmp ax, 255
        ja .bad
        mov dl, al
        call sep
        jc .bad
        call number
        jc .bad
        cmp ax, 100
        jae .y
        add ax, 1900
        cmp ax, 1980
        jae .y
        add ax, 100
.y:     mov cx, ax
        call skip
        cmp byte [si], 13
        jne .bad
        DOS 0x2B
        or al, al
        jnz .bad
        ret                     ; CF=0 after "or"
.bad:   stc
        ret
; "h[:m[:s[.c]]]"
settime_si:
        xor di, di              ; DI = minutes<<8 | hours is built in CX/DX
        xor cx, cx
        xor dx, dx
        call field
        jc .bad
        mov ch, al
        cmp byte [si], ':'
        jne .set
        inc si
        call field
        jc .bad
        mov cl, al
        cmp byte [si], ':'
        jne .set
        inc si
        call field
        jc .bad
        mov dh, al
        cmp byte [si], '.'
        jne .set
        inc si
        call field
        jc .bad
        mov dl, al
.set:   call skip
        cmp byte [si], 13
        jne .bad
        DOS 0x2D
        or al, al
        jnz .bad
        ret
.bad:   stc
        ret
field:  push cx
        push dx
        call number
        pop dx
        pop cx
        jc .r
        cmp ax, 100
        cmc
.r:     ret

number: xor bx, bx
        xor cx, cx
.l:     mov al, [si]
        sub al, '0'
        cmp al, 9
        ja .e
        inc si
        inc cx
        cmp cx, 4
        ja .bad
        xor ah, ah
        push ax
        mov ax, bx
        mov bp, 10
        push dx
        mul bp
        pop dx
        mov bx, ax
        pop ax
        add bx, ax
        jmp .l
.e:     mov ax, bx
        cmp cx, 1
        ret                     ; CF=1 if no digits
.bad:   stc
        ret
sep:    lodsb
        cmp al, '-'
        je .ok
        cmp al, '/'
        je .ok
        stc
        ret
.ok:    clc
        ret

; --- data ----------------------------------------------------------
cmdtab: db 'DIR     '
        dw c_dir
        db 'COPY    '
        dw c_copy
        db 'ERASE   '
        dw c_erase
        db 'DEL     '
        dw c_erase
        db 'REN     '
        dw c_rename
        db 'DATE    '
        dw c_date
        db 'TIME    '
        dw c_time
        db 'RENAME  '
        dw c_rename
        db 'TYPE    '
        dw c_type
        db 'REM     '
        dw c_rem
        db 'PAUSE   '
        dw c_pause
cmdtab_end:
exts:   db 'COMEXEBAT'
exts_end:
autoexec: db 0,'AUTOEXECBAT'
m_banner: db 13,10,'HK-DOS Command 1.1',13,10,'$'
weekdays: db 'SunMonTueWedThuFriSat'
m_curdate: db 'Current date is $'
m_newdate: db 13,10,'Enter new date: $'
m_baddate: db 13,10,'Invalid date$'
m_curtime: db 13,10,'Current time is $'
m_newtime: db 13,10,'Enter new time: $'
m_badtime: db 13,10,'Invalid time$'
m_switch: db 'Illegal switch',13,10,'$'
m_missing: db 'Missing file name',13,10,'$'
m_lost:   db 'Content of destination lost before copy',13,10,'$'
m_create: db 'File creation error',13,10,'$'
m_exebad: db 'Error in EXE file',13,10,'$'
m_crlf:   db 13,10,'$'
m_bad:    db 'Bad command or file name',13,10,'$'
m_drive:  db 'Invalid drive specification',13,10,'$'
m_nf:     db 'File not found',13,10,'$'
m_param:  db 'Invalid parameter',13,10,'$'
m_ren:    db 'Duplicate file name or File not found',13,10,'$'
m_self:   db 'File cannot be copied onto itself',13,10,'$'
m_space:  db 'Insufficient disk space',13,10,'$'
m_copied: db ' File(s) copied',13,10,'$'
m_files:  db ' File(s)',13,10,'$'
m_sure:   db 'Are you sure (Y/N)? $'
m_pause:  db 'Strike a key when ready . . . $'
m_term:   db 13,10,'Terminate batch job (Y/N)? $'
m_big:    db 'Program too big to fit in memory',13,10,'$'
m_wp:     db 'Write protect error$'
m_disk:   db 'Disk error$'
m_read:   db ' reading drive $'
m_write:  db ' writing drive $'
m_abort:  db 13,10,'Abort, Retry, Ignore? $'
batch:    db 0
copyerr:  db 0
batpos:   dw 0
inbuf:    db 128,0
          times 129 db 13

; uninitialised storage (not part of the file)
absolute $
line:     resb 128
batargs:  resb 128
execfcb:  resb 37
fcb1:     resb 37
fcb2:     resb 37
srcfcb:   resb 37
dstfcb:   resb 37
specfcb:  resb 37
first:    resb 16
dstpat:   resb 16
ents:     resb 16*8
argbuf:   resb 130
batfcb:   resb 37
dtabuf:   resb 64
numbuf:   resb 12
numend:
onechar:  resb 4
memtop:   resw 1
loadseg:  resw 1
old20:    resw 2
tailptr:  resw 1
count:    resw 1
avail:    resw 1
sp0:      resw 1
room:     resw 1
argax:    resw 1
imgpar:   resw 1
dest:     resw 1
startseg: resw 1
entry:    resw 2
hasdrv:   resb 1
wide:     resb 1
paged:    resb 1
column:   resb 1
rows:     resb 1
nent:     resb 1
nsrc:     resb 1
mode:     resb 1
curmode:  resb 1
plus:     resb 1
anyplus:  resb 1
vflag:    resb 1
hasdst:   resb 1
concat:   resb 1
dstopen:  resb 1
existed:  resb 1
selfsrc:  resb 1
srcasc:   resb 1
sdev:     resb 1
idx:      resb 1
sdate:    resw 1
stime:    resw 1
visit:    resw 1
year:     resw 1
md:       resw 1
hm:       resw 1
ok1:      resb 1
ok2:      resb 1
last:     resb 1
          resb 512
stack_top:
resident_end:
buffer:   resb BUFSIZE
