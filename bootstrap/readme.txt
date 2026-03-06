Origin: https://github.com/siraben/meta-yacc
Used to bootstrap the meta2-asm.S

# compile meta.c
cc -o meta2-c meta.c
# generate C version of meta2-asm
./meta2-c meta2-asm.txt meta2-asm-c
# compile this C version
cc -o meta2-asm-c meta2-asm-c.c
# use it to generate assembler version
./meta2-asm-c meta2-asm.txt meta2-asm.S