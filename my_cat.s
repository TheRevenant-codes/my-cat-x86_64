.intel_syntax noprefix
.globl _start

.section .bss
    .lcomm buffer, 4096
    .lcomm num_buf, 32

.section .rodata
    err_open_prefix: .asciz "my_cat: cannot open '"
    err_open_suffix: .asciz "': No such file or directory or permission denied\n"
    space_sep:       .asciz "  "
    spaces_pad:      .asciz "      "
    newline_char:    .byte 10

.section .text
_start:
    # Stack layout at entry:
    # [rsp]          = argc
    # [rsp + 8]      = argv[0]
    # [rsp + 16]     = argv[1]
    # ...
    # NULL marks end of argv

    mov rbx, [rsp]           # rbx = argc
    lea r12, [rsp + 16]      # r12 = pointer to argv[1]
    xor r13, r13             # r13 = flag_number_lines (0 = off, 1 = on)
    mov r14, 1               # r14 = current line number (starts at 1)
    mov r15, 1               # r15 = at_line_start (1 = true, print line num before next char)

    # Check if argv[1] exists
    cmp rbx, 1
    jle read_stdin           # No args -> read from stdin

    # Check if argv[1] is "-n"
    mov rdi, [r12]
    cmp byte ptr [rdi], '-'
    jne file_loop
    cmp byte ptr [rdi + 1], 'n'
    jne file_loop
    cmp byte ptr [rdi + 2], 0
    jne file_loop

    mov r13, 1               # Enable -n line numbering
    add r12, 8               # Advance argv pointer to argv[2]

    # If "-n" was the only argument, read from stdin
    cmp qword ptr [r12], 0
    je read_stdin

file_loop:
    mov rdi, [r12]           # Current filename pointer
    test rdi, rdi            # NULL pointer means end of argv
    jz exit_ok

    # sys_open(filename, O_RDONLY=0, mode=0)
    mov rax, 2
    xor rsi, rsi
    xor rdx, rdx
    syscall

    cmp rax, 0
    jl open_error            # Handle failed open cleanly on stderr

    push rax                 # Save opened fd on stack
    mov rdi, rax             # fd argument for stream_fd
    call stream_fd
    pop rdi                  # Restore fd to close it

    # sys_close(fd)
    mov rax, 3
    syscall

    add r12, 8               # Next argument
    jmp file_loop

read_stdin:
    xor rdi, rdi             # fd 0 = stdin
    call stream_fd
    jmp exit_ok

open_error:
    push r12                 # Save argv pointer
    push r15                 # Save at_line_start flag
    mov r15, [r12]           # Save failed filename pointer in r15

    # Print prefix to stderr (fd 2)
    lea rsi, [rip + err_open_prefix]
    call print_cstr_stderr

    # Print filename to stderr (fd 2)
    mov rsi, r15
    call print_cstr_stderr

    # Print suffix to stderr (fd 2)
    lea rsi, [rip + err_open_suffix]
    call print_cstr_stderr

    pop r15                  # Restore at_line_start flag
    pop r12                  # Restore argv pointer
    add r12, 8
    jmp file_loop

# -----------------------------------------------------------------------------
# stream_fd(rdi = fd)
# Reads chunks from fd into buffer and writes them to stdout (fd 1).
# If r13 == 1, inserts line numbers at the start of each line.
# -----------------------------------------------------------------------------
stream_fd:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 16

    mov rbx, rdi             # rbx = input fd

.read_chunk:
    xor rax, rax             # sys_read = 0
    mov rdi, rbx
    lea rsi, [rip + buffer]
    mov rdx, 4096
    syscall

    cmp rax, 0
    jle .done_fd             # 0 = EOF, <0 = read error

    mov r12, rax             # r12 = total bytes read in this chunk

    test r13, r13            # Are line numbers (-n) enabled?
    jz .raw_write

    # Line-numbered output path: scan byte by byte
    lea r8, [rip + buffer]   # r8 = current byte pointer
    xor r9, r9               # r9 = index in chunk

.byte_loop:
    cmp r9, r12
    jge .read_chunk

    cmp r15, 1               # Need line number at start of line?
    jne .emit_byte

    push r8
    push r9
    push r12
    mov rdi, r14
    call print_line_number
    pop r12
    pop r9
    pop r8
    inc r14                  # Increment line counter
    xor r15, r15             # No longer at start of line

.emit_byte:
    mov al, [r8 + r9]
    cmp al, 10               # '\n' (ASCII 10)?
    jne .write_single

    mov r15, 1               # Next byte starts a new line

.write_single:
    push r8
    push r9
    push r12
    mov rax, 1               # sys_write = 1
    mov rdi, 1               # stdout
    lea rsi, [r8 + r9]
    mov rdx, 1
    syscall
    pop r12
    pop r9
    pop r8

    inc r9
    jmp .byte_loop

.raw_write:
    # Fast path when -n is off: write entire buffer at once
    mov rdx, r12             # bytes read
    mov rax, 1               # sys_write = 1
    mov rdi, 1               # stdout
    lea rsi, [rip + buffer]
    syscall
    jmp .read_chunk

.done_fd:
    add rsp, 16
    pop r12
    pop rbx
    pop rbp
    ret

# -----------------------------------------------------------------------------
# print_line_number(rdi = unsigned 64-bit number)
# Prints a 6-digit padded line number + "  " to stdout (fd 1).
# -----------------------------------------------------------------------------
print_line_number:
    push rbp
    mov rbp, rsp
    push rbx
    push r12

    mov rax, rdi
    lea rdi, [rip + num_buf + 31]
    mov byte ptr [rdi], 0
    xor r12, r12             # digit count

    mov rbx, 10
.conv_loop:
    xor rdx, rdx
    div rbx                  # rax = quotient, rdx = remainder (0..9)
    add dl, '0'
    dec rdi
    mov [rdi], dl
    inc r12
    test rax, rax
    jnz .conv_loop

    # Pad leading spaces up to width 6
    mov rcx, 6
    sub rcx, r12
    jle .print_digits

.pad_loop:
    push rcx
    push rdi
    mov rax, 1
    mov rdi, 1
    lea rsi, [rip + spaces_pad]
    mov rdx, 1
    syscall
    pop rdi
    pop rcx
    dec rcx
    jnz .pad_loop

.print_digits:
    mov rsi, rdi             # start of ASCII digits
    mov rdx, r12             # digit length
    mov rax, 1
    mov rdi, 1
    syscall

    # Print two-space separator
    mov rax, 1
    mov rdi, 1
    lea rsi, [rip + space_sep]
    mov rdx, 2
    syscall

    pop r12
    pop rbx
    pop rbp
    ret

# -----------------------------------------------------------------------------
# print_cstr_stderr(rsi = null-terminated string pointer)
# Writes a C-style string to stderr (fd 2).
# -----------------------------------------------------------------------------
print_cstr_stderr:
    push rbp
    mov rbp, rsp
    push rbx

    mov rbx, rsi             # save string start
    xor rdx, rdx             # length counter = 0

.len_loop:
    cmp byte ptr [rbx + rdx], 0
    je .do_write
    inc rdx
    jmp .len_loop

.do_write:
    mov rax, 1               # sys_write = 1
    mov rdi, 2               # fd 2 = stderr
    mov rsi, rbx
    syscall

    pop rbx
    pop rbp
    ret

exit_ok:
    mov rax, 60
    xor rdi, rdi
    syscall
