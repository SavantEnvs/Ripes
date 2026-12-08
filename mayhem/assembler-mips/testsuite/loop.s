.text
loop:
  addu $t0, $t1, $t2
  slt $t3, $t0, $t1
  bne $t3, $zero, loop
  jal loop
  nop
  jr $ra
