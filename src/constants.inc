; Intel register encoding order (r16)
%define REG_AX 0
%define REG_CX 1
%define REG_DX 2
%define REG_BX 3
%define REG_SP 4
%define REG_BP 5
%define REG_SI 6
%define REG_DI 7

%define SEG_ES 0
%define SEG_CS 1
%define SEG_SS 2
%define SEG_DS 3
%define MEM_SIZE 1048576
%define PHYS_MASK 0xFFFFF
%define MAX_PROGRAM 32768
%define RUN_LIMIT 10000

%define READY 0
%define HALTED 1
%define FAULT 2
%define WAIT_INPUT 3

%define ERR_OPCODE 1
%define ERR_FETCH 2
%define ERR_MODRM 3
%define ERR_DIVIDE 4
%define ERR_SERVICE 5

%define ARITH_MASK 0x08D5
%define INCDEC_MASK 0x08D4
