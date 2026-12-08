.data
arr: .word 1, 2, 3, 0x10 / 4, (7 % 3) << 2
buf: .zero 16
str: .string "hello\n"
.equ N, 4 * 2
.text
main:
    la t0, arr
    li t1, N
    lw a0, 4(t0)
    add a0, a0, t1
    li a7, 1
    ecall
    li a7, 10
    ecall
