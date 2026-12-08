.data
val: .word 42, 7
.text
main:
    la $t0, val
    lw $a0, 0($t0)
    addi $a0, $a0, 1
    sll $t1, $a0, 2
    beq $t1, $zero, done
    li $v0, 1
    syscall
done:
    li $v0, 10
    syscall
