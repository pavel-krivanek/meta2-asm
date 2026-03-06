.intel_syntax noprefix

/* Opcode numbers stored in the generated rule tables. */
/* They are shared by the rule encoder below and the interpreter runtime here. */
.equ OP_CALL, 1
.equ OP_READ_LITERAL, 2
.equ OP_READ_ID, 3
.equ OP_READ_NUMBER, 4
.equ OP_READ_STRING, 5
.equ OP_INDENT_PLUS, 6
.equ OP_INDENT_MINUS, 7
.equ OP_GROUP, 8
.equ OP_SET_FLAG, 9
.equ OP_STAR, 10
.equ OP_OUTPUT_NL, 11
.equ OP_OUTPUT_INLINE, 12
.equ OP_END_OUTPUT, 13
.equ OP_ARG_LABEL_A, 14
.equ OP_ARG_LABEL_B, 15
.equ OP_ARG_TOKEN, 16
.equ OP_ARG_TEXT, 17
.equ OP_END_STAR, 18
.equ OP_END_EXP2, 19
.equ OP_END_EXP1, 20

/* ---------------------------------------------------------------------- */
/* Meta II self-hosting runtime for the assembler backend */
/* */
/* This file is emitted verbatim by meta2-asm.txt. */
/* */
/* Syntax: */
/* GAS / GNU as, Intel syntax */
/* */
/* ABI: */
/* System V AMD64 */
/* Integer / pointer arguments arrive in: */
/* rdi, rsi, rdx, rcx, r8, r9 */
/* Integer / pointer return value leaves in: */
/* rax */
/* */
/* Reading hints for someone coming from a simpler assembler (for example Z80): */
/* - "symbol[rip]" means: access a global variable near the current instruction. */
/* - "DWORD PTR" means 32-bit memory access, "QWORD PTR" means 64-bit. */
/* - Most functions below use a simple stack frame with rbp as a fixed base. */
/* - The parser itself is table-driven: */
/* each grammar rule is an array of 64-bit words (opcodes + operands), */
/* and parse_exp1 / parse_exp2 interpret those tables. */
/* */
/* High-level runtime state: */
/* output_file_name         char *  argv[2], used if we must delete partial output */
/* input_text               char *  entire input file in memory */
/* current_token_text       char *  latest matched token */
/* output_stream            FILE *  generated assembly is written here */
/* auto_label_a_counter     int     counter for Meta's *1 labels */
/* auto_label_b_counter     int     counter for Meta's *2 labels */
/* pending_label_mask       int     bit 0 controls A-label advance, bit 1 B-label */
/* input_index              int     current position in input_text */
/* parse_success_flag       int     last parse result: 0 = fail, nonzero = success */
/* current_indent_columns   int     current indentation for emitted text */
/* at_start_of_line         int     whether the next emit() should indent */
/* current_input_line       int     line counter for diagnostics */
/* ---------------------------------------------------------------------- */
	.file	"meta2_runtime.c"
	.intel_syntax noprefix
	.text

/* Global parser / emitter state ------------------------------------------------ */
	.local	output_file_name
	.comm	output_file_name,8,8
	.local	input_text
	.comm	input_text,8,8
	.local	current_token_text
	.comm	current_token_text,8,8
	.local	output_stream
	.comm	output_stream,8,8
	.local	auto_label_a_counter
	.comm	auto_label_a_counter,4,4
	.local	auto_label_b_counter
	.comm	auto_label_b_counter,4,4
	.data
	.align 4
	.type	pending_label_mask, @object
	.size	pending_label_mask, 4
pending_label_mask:
	.long	3
	.local	input_index
	.comm	input_index,4,4
	.local	parse_success_flag
	.comm	parse_success_flag,4,4
	.local	current_indent_columns
	.comm	current_indent_columns,4,4
	.local	at_start_of_line
	.comm	at_start_of_line,4,4
	.align 4
	.type	current_input_line, @object
	.size	current_input_line, 4
current_input_line:
	.long	1
	.text
	.type	skip_whitespace, @function

/* ---------------------------------------------------------------------- */
/* void skip_whitespace(void) */
/* */
/* Advance input_index while the current input byte is classified as */
/* whitespace by libc's ctype table. */
/* */
/* Side effects: */
/* - increments current_input_line for every '\n' skipped */
/* - leaves input_index at the first non-whitespace byte */
/* ---------------------------------------------------------------------- */
skip_whitespace:
	push	rbp
	mov	rbp, rsp
	jmp	.L_skip_whitespace_loop_test                            /* while (isspace((unsigned char)input_text[input_index])) { */
.L_skip_whitespace_consume_one_char:
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == '\n') { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	al, 10                                                  /* if (input_text[input_index] == '\n') { */
	jne	.L_skip_whitespace_advance_index_only
	mov	eax, DWORD PTR current_input_line[rip]                  /* current_input_line++; */
	add	eax, 1
	mov	DWORD PTR current_input_line[rip], eax
.L_skip_whitespace_advance_index_only:
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
.L_skip_whitespace_loop_test:
	call	__ctype_b_loc                                           /* while (isspace((unsigned char)input_text[input_index])) { */
	mov	rax, QWORD PTR [rax]                                    /* while (isspace((unsigned char)input_text[input_index])) { */
	mov	rcx, QWORD PTR input_text[rip]
	mov	edx, DWORD PTR input_index[rip]
	movsx	rdx, edx
	add	rdx, rcx
	movzx	edx, BYTE PTR [rdx]
	movzx	edx, dl
	add	rdx, rdx
	add	rax, rdx
	movzx	eax, WORD PTR [rax]
	movzx	eax, ax
	and	eax, 8192
	test	eax, eax
	jne	.L_skip_whitespace_consume_one_char
	nop                                                             /* } */
	nop
	pop	rbp
	ret
	.size	skip_whitespace, .-skip_whitespace
	.section	.rodata
	.align 8
msg_out_of_memory_allocating_token:
	.string	"out of memory while allocating token\n"
	.text
	.type	make_token, @function

/* ---------------------------------------------------------------------- */
/* void make_token(int start_index) */
/* */
/* Replace current_token_text with a fresh heap copy of: */
/* input_text[start_index .. input_index) */
/* ---------------------------------------------------------------------- */
make_token:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	DWORD PTR [rbp-20], edi
	mov	eax, DWORD PTR input_index[rip]                         /* int length = input_index - sp; */
	sub	eax, DWORD PTR [rbp-20]                                 /* int length = input_index - sp; */
	mov	DWORD PTR [rbp-4], eax
	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */
	mov	rdi, rax
	call	free
	mov	eax, DWORD PTR [rbp-4]                                  /* current_token_text = (char *)malloc((size_t)length + 1); */
	cdqe
	add	rax, 1                                                  /* current_token_text = (char *)malloc((size_t)length + 1); */
	mov	rdi, rax
	call	malloc
	mov	QWORD PTR current_token_text[rip], rax                  /* current_token_text = (char *)malloc((size_t)length + 1); */
	mov	rax, QWORD PTR current_token_text[rip]                  /* if (!current_token_text) { */
	test	rax, rax                                                /* if (!current_token_text) { */
	jne	.L_make_token_allocation_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "out of memory while allocating token\n"); */
	mov	rcx, rax
	mov	edx, 37
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_out_of_memory_allocating_token
	call	fwrite
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_make_token_allocation_ok:
	mov	rdx, QWORD PTR current_token_text[rip]                  /* current_token_text[length] = 0; */
	mov	eax, DWORD PTR [rbp-4]
	cdqe
	add	rax, rdx
	mov	BYTE PTR [rax], 0                                       /* current_token_text[length] = 0; */
	mov	eax, DWORD PTR [rbp-4]                                  /* memcpy(current_token_text, &input_text[sp], (size_t)length); */
	movsx	rdx, eax
	mov	rcx, QWORD PTR input_text[rip]
	mov	eax, DWORD PTR [rbp-20]
	cdqe
	add	rcx, rax                                                /* memcpy(current_token_text, &input_text[sp], (size_t)length); */
	mov	rax, QWORD PTR current_token_text[rip]                  /* memcpy(current_token_text, &input_text[sp], (size_t)length); */
	mov	rsi, rcx
	mov	rdi, rax
	call	memcpy
	nop                                                             /* } */
	leave
	ret
	.size	make_token, .-make_token
	.section	.rodata
str_escaped_newline:
	.string	"\\n"
str_escaped_double_quote:
	.string	"\\\""
str_escaped_single_quote:
	.string	"\\'"
str_escaped_backslash:
	.string	"\\\\"
	.text
	.type	emit_token, @function

/* ---------------------------------------------------------------------- */
/* void emit_token(void) */
/* */
/* Print current_token_text to output_stream. */
/* */
/* If the token was originally written as a Meta string (starts with */
/* ''' or 'tilde'), emit it as a normal assembler string literal and escape */
/* newline, quote and backslash characters. */
/* Otherwise print it as plain text. */
/* ---------------------------------------------------------------------- */
emit_token:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	rax, QWORD PTR current_token_text[rip]                  /* if (current_token_text[0] == '\'' || current_token_text[0] == 'tilde') { */
	movzx	eax, BYTE PTR [rax]
	cmp	al, 39                                                  /* if (current_token_text[0] == '\'' || current_token_text[0] == 'tilde') { */
	je	.L_emit_token_as_quoted_string
	mov	rax, QWORD PTR current_token_text[rip]                  /* if (current_token_text[0] == '\'' || current_token_text[0] == 'tilde') { */
	movzx	eax, BYTE PTR [rax]
	cmp	al, 126                                                 /* if (current_token_text[0] == '\'' || current_token_text[0] == 'tilde') { */
	jne	.L_emit_token_as_plain_text
.L_emit_token_as_quoted_string:
	mov	rax, QWORD PTR current_token_text[rip]                  /* d = current_token_text[0]; */
	movzx	eax, BYTE PTR [rax]                                     /* d = current_token_text[0]; */
	mov	BYTE PTR [rbp-5], al
	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, "\""); */
	mov	rsi, rax
	mov	edi, 34
	call	fputc
	mov	DWORD PTR [rbp-4], 1                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
	jmp	.L_emit_token_quote_loop_test                           /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
.L_emit_token_quote_loop_body:
	mov	rdx, QWORD PTR current_token_text[rip]                  /* switch (current_token_text[i]) { */
	mov	eax, DWORD PTR [rbp-4]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	movsx	eax, al
	cmp	eax, 92                                                 /* switch (current_token_text[i]) { */
	je	.L_emit_token_case_backslash
	cmp	eax, 92
	jg	.L_emit_token_case_plain_char
	cmp	eax, 39
	je	.L_emit_token_case_single_quote
	cmp	eax, 39
	jg	.L_emit_token_case_plain_char
	cmp	eax, 10
	je	.L_emit_token_case_newline
	cmp	eax, 34
	je	.L_emit_token_case_double_quote
	jmp	.L_emit_token_case_plain_char
.L_emit_token_case_newline:
	mov	rax, QWORD PTR output_stream[rip]                       /* case '\n': fprintf(output_stream, "\\n"); break; */
	mov	rcx, rax
	mov	edx, 2
	mov	esi, 1
	mov	edi, OFFSET FLAT:str_escaped_newline
	call	fwrite
	jmp	.L_emit_token_after_one_escaped_char                    /* case '\n': fprintf(output_stream, "\\n"); break; */
.L_emit_token_case_double_quote:
	mov	rax, QWORD PTR output_stream[rip]                       /* case '"':  fprintf(output_stream, "\\\""); break; */
	mov	rcx, rax
	mov	edx, 2
	mov	esi, 1
	mov	edi, OFFSET FLAT:str_escaped_double_quote
	call	fwrite
	jmp	.L_emit_token_after_one_escaped_char                    /* case '"':  fprintf(output_stream, "\\\""); break; */
.L_emit_token_case_single_quote:
	mov	rax, QWORD PTR output_stream[rip]                       /* case '\'': fprintf(output_stream, "\\\'"); break; */
	mov	rcx, rax
	mov	edx, 2
	mov	esi, 1
	mov	edi, OFFSET FLAT:str_escaped_single_quote
	call	fwrite
	jmp	.L_emit_token_after_one_escaped_char                    /* case '\'': fprintf(output_stream, "\\\'"); break; */
.L_emit_token_case_backslash:
	mov	rax, QWORD PTR output_stream[rip]                       /* case '\\': fprintf(output_stream, "\\\\"); break; */
	mov	rcx, rax
	mov	edx, 2
	mov	esi, 1
	mov	edi, OFFSET FLAT:str_escaped_backslash
	call	fwrite
	jmp	.L_emit_token_after_one_escaped_char                    /* case '\\': fprintf(output_stream, "\\\\"); break; */
.L_emit_token_case_plain_char:
	mov	rdx, QWORD PTR current_token_text[rip]                  /* default:   fprintf(output_stream, "%c", current_token_text[i]); break; */
	mov	eax, DWORD PTR [rbp-4]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	movsx	eax, al                                                 /* default:   fprintf(output_stream, "%c", current_token_text[i]); break; */
	mov	rdx, QWORD PTR output_stream[rip]
	mov	rsi, rdx
	mov	edi, eax
	call	fputc
	nop                                                             /* default:   fprintf(output_stream, "%c", current_token_text[i]); break; */
.L_emit_token_after_one_escaped_char:
	add	DWORD PTR [rbp-4], 1                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
.L_emit_token_quote_loop_test:
	mov	rdx, QWORD PTR current_token_text[rip]                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
	mov	eax, DWORD PTR [rbp-4]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
	je	.L_emit_token_reached_closing_delimiter
	mov	rdx, QWORD PTR current_token_text[rip]                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
	mov	eax, DWORD PTR [rbp-4]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	BYTE PTR [rbp-5], al                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */
	jne	.L_emit_token_quote_loop_body
.L_emit_token_reached_closing_delimiter:
	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, "\""); */
	mov	rsi, rax
	mov	edi, 34
	call	fputc
	jmp	.L_emit_token_done                                      /* return; */
.L_emit_token_as_plain_text:
	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(output_stream, "%s", current_token_text); */
	mov	rdx, QWORD PTR output_stream[rip]
	mov	rsi, rdx
	mov	rdi, rax
	call	fputs
.L_emit_token_done:
	leave                                                           /* } */
	ret
	.size	emit_token, .-emit_token
	.section	.rodata
str_empty:
	.string	""
fmt_indent_and_text:
	.string	"%*s%s"
	.text
	.type	emit, @function

/* ---------------------------------------------------------------------- */
/* void emit(const char *text) */
/* */
/* Emit text to output_stream. */
/* If we are at the start of a line, first output current_indent_columns */
/* spaces.  After the first character sequence is emitted, clear the */
/* at_start_of_line flag. */
/* ---------------------------------------------------------------------- */
emit:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	QWORD PTR [rbp-8], rdi
	mov	eax, DWORD PTR at_start_of_line[rip]                    /* fprintf(output_stream, "%*s%s", at_start_of_line ? current_indent_columns : 0, "", text); */
	test	eax, eax                                                /* fprintf(output_stream, "%*s%s", at_start_of_line ? current_indent_columns : 0, "", text); */
	je	.L_emit_not_at_line_start
	mov	eax, DWORD PTR current_indent_columns[rip]              /* fprintf(output_stream, "%*s%s", at_start_of_line ? current_indent_columns : 0, "", text); */
	jmp	.L_emit_have_indent_amount
.L_emit_not_at_line_start:
	mov	eax, 0                                                  /* fprintf(output_stream, "%*s%s", at_start_of_line ? current_indent_columns : 0, "", text); */
.L_emit_have_indent_amount:
	mov	rdi, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, "%*s%s", at_start_of_line ? current_indent_columns : 0, "", text); */
	mov	rdx, QWORD PTR [rbp-8]
	mov	r8, rdx
	mov	ecx, OFFSET FLAT:str_empty
	mov	edx, eax
	mov	esi, OFFSET FLAT:fmt_indent_and_text
	mov	eax, 0
	call	fprintf
	mov	DWORD PTR at_start_of_line[rip], 0                      /* at_start_of_line = 0; */
	nop                                                             /* } */
	leave
	ret
	.size	emit, .-emit
	.section	.rodata
fmt_auto_label_a:
	.string	"a%02d "
	.text
	.type	emit_label_a, @function

/* ---------------------------------------------------------------------- */
/* void emit_label_a(void) */
/* */
/* Emit Meta's synthetic label "*1", formatted here as "aNN ". */
/* pending_label_mask controls whether the counter advances on this use. */
/* ---------------------------------------------------------------------- */
emit_label_a:
	push	rbp
	mov	rbp, rsp
	mov	eax, DWORD PTR pending_label_mask[rip]                  /* auto_label_a_counter += (pending_label_mask & 1); */
	and	eax, 1
	mov	edx, eax
	mov	eax, DWORD PTR auto_label_a_counter[rip]                /* auto_label_a_counter += (pending_label_mask & 1); */
	add	eax, edx
	mov	DWORD PTR auto_label_a_counter[rip], eax
	mov	edx, DWORD PTR auto_label_a_counter[rip]                /* fprintf(output_stream, "a%02d ", auto_label_a_counter); */
	mov	rax, QWORD PTR output_stream[rip]
	mov	esi, OFFSET FLAT:fmt_auto_label_a
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	eax, DWORD PTR pending_label_mask[rip]                  /* pending_label_mask &= 2; */
	and	eax, 2
	mov	DWORD PTR pending_label_mask[rip], eax
	nop                                                             /* } */
	pop	rbp
	ret
	.size	emit_label_a, .-emit_label_a
	.section	.rodata
fmt_auto_label_b:
	.string	"b%02d "
	.text
	.type	emit_label_b, @function

/* ---------------------------------------------------------------------- */
/* void emit_label_b(void) */
/* */
/* Emit Meta's synthetic label "*2", formatted here as "bNN ". */
/* pending_label_mask controls whether the counter advances on this use. */
/* ---------------------------------------------------------------------- */
emit_label_b:
	push	rbp
	mov	rbp, rsp
	mov	eax, DWORD PTR pending_label_mask[rip]                  /* auto_label_b_counter += (pending_label_mask & 2) >> 1; */
	sar	eax
	and	eax, 1
	mov	edx, eax
	mov	eax, DWORD PTR auto_label_b_counter[rip]                /* auto_label_b_counter += (pending_label_mask & 2) >> 1; */
	add	eax, edx
	mov	DWORD PTR auto_label_b_counter[rip], eax
	mov	edx, DWORD PTR auto_label_b_counter[rip]                /* fprintf(output_stream, "b%02d ", auto_label_b_counter); */
	mov	rax, QWORD PTR output_stream[rip]
	mov	esi, OFFSET FLAT:fmt_auto_label_b
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	eax, DWORD PTR pending_label_mask[rip]                  /* pending_label_mask &= 1; */
	and	eax, 1
	mov	DWORD PTR pending_label_mask[rip], eax
	nop                                                             /* } */
	pop	rbp
	ret
	.size	emit_label_b, .-emit_label_b
	.type	emit_newline, @function

/* ---------------------------------------------------------------------- */
/* void emit_newline(void) */
/* */
/* Finish the current output line and reset the label mask so the next */
/* line may allocate both an A label and a B label again. */
/* ---------------------------------------------------------------------- */
emit_newline:
	push	rbp
	mov	rbp, rsp
	mov	DWORD PTR at_start_of_line[rip], 1                      /* at_start_of_line = 1; */
	mov	DWORD PTR pending_label_mask[rip], 3                    /* pending_label_mask = 3; */
	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, "\n"); */
	mov	rsi, rax
	mov	edi, 10
	call	fputc
	nop                                                             /* } */
	pop	rbp
	ret
	.size	emit_newline, .-emit_newline
	.type	read_literal, @function

/* ---------------------------------------------------------------------- */
/* void read_literal(const char *literal) */
/* */
/* Try to match a fixed literal from the current input position. */
/* */
/* On success: */
/* parse_success_flag = 1 */
/* current_token_text = matched literal */
/* */
/* On failure: */
/* input_index is restored to its original value */
/* parse_success_flag = 0 */
/* ---------------------------------------------------------------------- */
read_literal:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	QWORD PTR [rbp-24], rdi
	call	skip_whitespace                                         /* skip_whitespace(); */
	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */
	mov	DWORD PTR [rbp-8], eax
	mov	DWORD PTR [rbp-4], 0                                    /* i = 0; */
	jmp	.L_read_literal_loop_test                               /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
.L_read_literal_loop_body:
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
	add	DWORD PTR [rbp-4], 1                                    /* i++; */
.L_read_literal_loop_test:
	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	je	.L_read_literal_loop_done
	mov	eax, DWORD PTR [rbp-4]                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	movsx	rdx, eax
	mov	rax, QWORD PTR [rbp-24]
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	je	.L_read_literal_loop_done
	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	edx, BYTE PTR [rax]
	mov	eax, DWORD PTR [rbp-4]                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	movsx	rcx, eax
	mov	rax, QWORD PTR [rbp-24]
	add	rax, rcx
	movzx	eax, BYTE PTR [rax]                                     /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	cmp	dl, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */
	je	.L_read_literal_loop_body
.L_read_literal_loop_done:
	mov	eax, DWORD PTR [rbp-4]                                  /* if (!l[i]) { */
	movsx	rdx, eax
	mov	rax, QWORD PTR [rbp-24]
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* if (!l[i]) { */
	jne	.L_read_literal_failed
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	mov	eax, DWORD PTR [rbp-8]                                  /* make_token(e); */
	mov	edi, eax
	call	make_token
	jmp	.L_read_literal_done                                    /* } */
.L_read_literal_failed:
	mov	eax, DWORD PTR [rbp-8]                                  /* input_index = e; */
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */
.L_read_literal_done:
	nop                                                             /* } */
	leave
	ret
	.size	read_literal, .-read_literal
	.type	read_id, @function

/* ---------------------------------------------------------------------- */
/* void read_id(void) */
/* */
/* Parse an identifier: */
/* first char  = alphabetic */
/* later chars = alphanumeric */
/* ---------------------------------------------------------------------- */
read_id:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	call	skip_whitespace                                         /* skip_whitespace(); */
	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */
	mov	DWORD PTR [rbp-4], eax
	call	__ctype_b_loc                                           /* if (isalpha((unsigned char)input_text[input_index])) { */
	mov	rax, QWORD PTR [rax]                                    /* if (isalpha((unsigned char)input_text[input_index])) { */
	mov	rcx, QWORD PTR input_text[rip]
	mov	edx, DWORD PTR input_index[rip]
	movsx	rdx, edx
	add	rdx, rcx
	movzx	edx, BYTE PTR [rdx]
	movzx	edx, dl
	add	rdx, rdx
	add	rax, rdx
	movzx	eax, WORD PTR [rax]
	movzx	eax, ax
	and	eax, 1024
	test	eax, eax                                                /* if (isalpha((unsigned char)input_text[input_index])) { */
	je	.L_read_id_first_char_failed
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	jmp	.L_read_id_rest_loop_test                               /* while (isalnum((unsigned char)input_text[input_index])) { */
.L_read_id_first_char_failed:
	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */
	jmp	.L_read_id_done                                         /* return; */
.L_read_id_rest_loop_body:
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
.L_read_id_rest_loop_test:
	call	__ctype_b_loc                                           /* while (isalnum((unsigned char)input_text[input_index])) { */
	mov	rax, QWORD PTR [rax]                                    /* while (isalnum((unsigned char)input_text[input_index])) { */
	mov	rcx, QWORD PTR input_text[rip]
	mov	edx, DWORD PTR input_index[rip]
	movsx	rdx, edx
	add	rdx, rcx
	movzx	edx, BYTE PTR [rdx]
	movzx	edx, dl
	add	rdx, rdx
	add	rax, rdx
	movzx	eax, WORD PTR [rax]
	movzx	eax, ax
	and	eax, 8
	test	eax, eax
	jne	.L_read_id_rest_loop_body
	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */
	mov	edi, eax
	call	make_token
.L_read_id_done:
	leave                                                           /* } */
	ret
	.size	read_id, .-read_id
	.type	read_number, @function

/* ---------------------------------------------------------------------- */
/* void read_number(void) */
/* */
/* Parse an optional leading '-' followed by one or more decimal digits. */
/* ---------------------------------------------------------------------- */
read_number:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	call	skip_whitespace                                         /* skip_whitespace(); */
	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */
	mov	DWORD PTR [rbp-4], eax
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == '-') { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	al, 45                                                  /* if (input_text[input_index] == '-') { */
	jne	.L_read_number_check_first_digit
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
.L_read_number_check_first_digit:
	call	__ctype_b_loc                                           /* if (isdigit((unsigned char)input_text[input_index])) { */
	mov	rax, QWORD PTR [rax]                                    /* if (isdigit((unsigned char)input_text[input_index])) { */
	mov	rcx, QWORD PTR input_text[rip]
	mov	edx, DWORD PTR input_index[rip]
	movsx	rdx, edx
	add	rdx, rcx
	movzx	edx, BYTE PTR [rdx]
	movzx	edx, dl
	add	rdx, rdx
	add	rax, rdx
	movzx	eax, WORD PTR [rax]
	movzx	eax, ax
	and	eax, 2048
	test	eax, eax                                                /* if (isdigit((unsigned char)input_text[input_index])) { */
	je	.L_read_number_first_digit_failed
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	jmp	.L_read_number_rest_loop_test                           /* while (isdigit((unsigned char)input_text[input_index])) { */
.L_read_number_first_digit_failed:
	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = e; */
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */
	jmp	.L_read_number_done                                     /* return; */
.L_read_number_rest_loop_body:
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
.L_read_number_rest_loop_test:
	call	__ctype_b_loc                                           /* while (isdigit((unsigned char)input_text[input_index])) { */
	mov	rax, QWORD PTR [rax]                                    /* while (isdigit((unsigned char)input_text[input_index])) { */
	mov	rcx, QWORD PTR input_text[rip]
	mov	edx, DWORD PTR input_index[rip]
	movsx	rdx, edx
	add	rdx, rcx
	movzx	edx, BYTE PTR [rdx]
	movzx	edx, dl
	add	rdx, rdx
	add	rax, rdx
	movzx	eax, WORD PTR [rax]
	movzx	eax, ax
	and	eax, 2048
	test	eax, eax
	jne	.L_read_number_rest_loop_body
	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */
	mov	edi, eax
	call	make_token
.L_read_number_done:
	leave                                                           /* } */
	ret
	.size	read_number, .-read_number
	.type	read_string, @function

/* ---------------------------------------------------------------------- */
/* void read_string(void) */
/* */
/* Parse a Meta string token delimited by either: */
/* '...' */
/* tilde...tilde */
/* */
/* The whole token, including delimiters, is copied into current_token_text. */
/* ---------------------------------------------------------------------- */
read_string:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	call	skip_whitespace                                         /* skip_whitespace(); */
	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */
	mov	DWORD PTR [rbp-4], eax
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == '\'' || input_text[input_index] == 'tilde') { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	al, 39                                                  /* if (input_text[input_index] == '\'' || input_text[input_index] == 'tilde') { */
	je	.L_read_string_has_opening_delimiter
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == '\'' || input_text[input_index] == 'tilde') { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	al, 126                                                 /* if (input_text[input_index] == '\'' || input_text[input_index] == 'tilde') { */
	jne	.L_read_string_no_opening_delimiter
.L_read_string_has_opening_delimiter:
	mov	rcx, QWORD PTR input_text[rip]                          /* delim = input_text[input_index++]; */
	mov	eax, DWORD PTR input_index[rip]                         /* delim = input_text[input_index++]; */
	lea	edx, [rax+1]
	mov	DWORD PTR input_index[rip], edx
	cdqe
	add	rax, rcx                                                /* delim = input_text[input_index++]; */
	movzx	eax, BYTE PTR [rax]                                     /* delim = input_text[input_index++]; */
	mov	BYTE PTR [rbp-5], al
	jmp	.L_read_string_body_loop_test                           /* while (input_text[input_index] && input_text[input_index] != delim) { */
.L_read_string_body_loop_body:
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == '\n') { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	al, 10                                                  /* if (input_text[input_index] == '\n') { */
	jne	.L_read_string_not_newline_inside_body
	mov	eax, DWORD PTR current_input_line[rip]                  /* current_input_line++; */
	add	eax, 1
	mov	DWORD PTR current_input_line[rip], eax
.L_read_string_not_newline_inside_body:
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
.L_read_string_body_loop_test:
	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && input_text[input_index] != delim) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* while (input_text[input_index] && input_text[input_index] != delim) { */
	je	.L_read_string_body_loop_done
	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && input_text[input_index] != delim) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	BYTE PTR [rbp-5], al                                    /* while (input_text[input_index] && input_text[input_index] != delim) { */
	jne	.L_read_string_body_loop_body
.L_read_string_body_loop_done:
	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == delim) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	cmp	BYTE PTR [rbp-5], al                                    /* if (input_text[input_index] == delim) { */
	jne	.L_read_string_maybe_hit_eof
	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */
	add	eax, 1
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */
	mov	edi, eax
	call	make_token
	jmp	.L_read_string_done_after_started_string                /* if (input_text[input_index] == delim) { */
.L_read_string_maybe_hit_eof:
	mov	rdx, QWORD PTR input_text[rip]                          /* } else if (!input_text[input_index]) { */
	mov	eax, DWORD PTR input_index[rip]
	cdqe
	add	rax, rdx
	movzx	eax, BYTE PTR [rax]
	test	al, al                                                  /* } else if (!input_text[input_index]) { */
	jne	.L_read_string_done_after_started_string
	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = e; */
	mov	DWORD PTR input_index[rip], eax
	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */
	jmp	.L_read_string_done_after_started_string                /* if (input_text[input_index] == delim) { */
.L_read_string_no_opening_delimiter:
	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */
	jmp	.L_read_string_done                                     /* } */
.L_read_string_done_after_started_string:
	nop                                                             /* if (input_text[input_index] == delim) { */
.L_read_string_done:
	nop                                                             /* } */
	leave
	ret
	.size	read_string, .-read_string
	.section	.rodata
	.align 8
fmt_parse_error:
	.string	"Error in current_input_line %i at token '%s'\n"
	.text
	.type	maybe_error, @function

/* ---------------------------------------------------------------------- */
/* void maybe_error(void) */
/* */
/* Meta II semantics: */
/* - first item in a sequence may fail silently */
/* - later items are committed, so failure is fatal */
/* */
/* This helper implements the fatal case: */
/* print a diagnostic, delete partial output, free buffers, exit(1). */
/* ---------------------------------------------------------------------- */
maybe_error:
	push	rbp
	mov	rbp, rsp
	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (!parse_success_flag) { */
	test	eax, eax                                                /* if (!parse_success_flag) { */
	jne	.L_maybe_error_done_no_error
	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(stderr, "Error in current_input_line %i at token '%s'\n", current_input_line, current_token_text ? current_token_text : ""); */
	test	rax, rax                                                /* fprintf(stderr, "Error in current_input_line %i at token '%s'\n", current_input_line, current_token_text ? current_token_text : ""); */
	je	.L_maybe_error_use_empty_token
	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(stderr, "Error in current_input_line %i at token '%s'\n", current_input_line, current_token_text ? current_token_text : ""); */
	jmp	.L_maybe_error_have_token_pointer
.L_maybe_error_use_empty_token:
	mov	eax, OFFSET FLAT:str_empty                              /* fprintf(stderr, "Error in current_input_line %i at token '%s'\n", current_input_line, current_token_text ? current_token_text : ""); */
.L_maybe_error_have_token_pointer:
	mov	edx, DWORD PTR current_input_line[rip]                  /* fprintf(stderr, "Error in current_input_line %i at token '%s'\n", current_input_line, current_token_text ? current_token_text : ""); */
	mov	rdi, QWORD PTR stderr[rip]
	mov	rcx, rax
	mov	esi, OFFSET FLAT:fmt_parse_error
	mov	eax, 0
	call	fprintf
	mov	rax, QWORD PTR output_stream[rip]                       /* if (output_stream) { */
	test	rax, rax                                                /* if (output_stream) { */
	je	.L_maybe_error_after_optional_output_cleanup
	mov	rax, QWORD PTR output_stream[rip]                       /* fclose(output_stream); */
	mov	rdi, rax
	call	fclose
	mov	rax, QWORD PTR output_file_name[rip]                    /* remove(output_file_name); */
	mov	rdi, rax
	call	remove
.L_maybe_error_after_optional_output_cleanup:
	mov	rax, QWORD PTR input_text[rip]                          /* free(input_text); */
	mov	rdi, rax
	call	free
	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */
	mov	rdi, rax
	call	free
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_maybe_error_done_no_error:
	nop                                                             /* } */
	pop	rbp
	ret
	.size	maybe_error, .-maybe_error
	.type	after_inline_string, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *after_inline_string(const uint64_t *pc) */
/* */
/* In the rule table, some opcodes are followed by an inline NUL-terminated */
/* byte string, padded up to the next 8-byte boundary. */
/* */
/* Given pc pointing at the opcode word, return the first 64-bit word */
/* after that padded string. */
/* ---------------------------------------------------------------------- */
after_inline_string:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	QWORD PTR [rbp-24], rdi
	mov	rax, QWORD PTR [rbp-24]                                 /* const char *text = (const char *)(pc + 1); */
	add	rax, 8
	mov	QWORD PTR [rbp-8], rax
	mov	rax, QWORD PTR [rbp-8]                                  /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */
	mov	rdi, rax
	call	strlen
	lea	rdx, [rax+1]                                            /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */
	mov	rax, QWORD PTR [rbp-8]
	add	rax, rdx
	mov	QWORD PTR [rbp-16], rax                                 /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */
	mov	rax, QWORD PTR [rbp-16]                                 /* q = (q + 7u) & tilde(uintptr_t)7u; */
	add	rax, 7
	and	rax, -8                                                 /* q = (q + 7u) & tilde(uintptr_t)7u; */
	mov	QWORD PTR [rbp-16], rax
	mov	rax, QWORD PTR [rbp-16]                                 /* return (const Word *)q; */
	leave                                                           /* } */
	ret
	.size	after_inline_string, .-after_inline_string
	.section	.rodata
	.align 8
fmt_invalid_output_opcode_while_skipping:
	.string	"invalid output opcode %llu while skipping\n"
	.text
	.type	skip_output, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *skip_output(const uint64_t *pc) */
/* */
/* Structural scanner used when we want to jump over an output item */
/* without executing it.  It stops at OP_END_OUTPUT. */
/* ---------------------------------------------------------------------- */
skip_output:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	QWORD PTR [rbp-8], rdi
.L_skip_output_loop:
	mov	rax, QWORD PTR [rbp-8]                                  /* switch ((int)*pc) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 17                                                 /* switch ((int)*pc) { */
	je	.L_skip_output_skip_inline_text
	cmp	eax, 17
	jg	.L_skip_output_invalid_opcode
	cmp	eax, 13
	je	.L_skip_output_found_end_marker
	cmp	eax, 13
	jl	.L_skip_output_invalid_opcode
	sub	eax, 14
	cmp	eax, 2
	ja	.L_skip_output_invalid_opcode
	jmp	.L_skip_output_skip_simple_arg
.L_skip_output_found_end_marker:
	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */
	add	rax, 8
	jmp	.L_skip_output_done
.L_skip_output_skip_simple_arg:
	add	QWORD PTR [rbp-8], 8                                    /* pc++; */
	jmp	.L_skip_output_next_item                                /* break; */
.L_skip_output_skip_inline_text:
	mov	rax, QWORD PTR [rbp-8]                                  /* pc = after_inline_string(pc); */
	mov	rdi, rax
	call	after_inline_string
	mov	QWORD PTR [rbp-8], rax
	jmp	.L_skip_output_next_item                                /* break; */
.L_skip_output_invalid_opcode:
	mov	rax, QWORD PTR [rbp-8]                                  /* fprintf(stderr, "invalid output opcode %llu while skipping\n", (unsigned long long)*pc); */
	mov	rdx, QWORD PTR [rax]
	mov	rax, QWORD PTR stderr[rip]
	mov	esi, OFFSET FLAT:fmt_invalid_output_opcode_while_skipping
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_skip_output_next_item:
	jmp	.L_skip_output_loop                                     /* switch ((int)*pc) { */
.L_skip_output_done:
	leave                                                           /* } */
	ret
	.size	skip_output, .-skip_output
	.section	.rodata
msg_missing_op_end_star:
	.string	"missing OP_END_STAR\n"
	.align 8
fmt_invalid_item_opcode_while_skipping:
	.string	"invalid item opcode %llu while skipping\n"
	.text
	.type	skip_item, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *skip_item(const uint64_t *pc) */
/* */
/* Structural scanner for one parse item. */
/* */
/* This is the "find the next instruction" helper used by: */
/* - skip_exp2() */
/* - skip_to_end_exp1() */
/* - OP_STAR handling */
/* */
/* It does not parse input.  It only walks over the encoded rule stream. */
/* ---------------------------------------------------------------------- */
skip_item:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	QWORD PTR [rbp-24], rdi
	mov	rax, QWORD PTR [rbp-24]                                 /* switch ((int)*pc) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 12                                                 /* switch ((int)*pc) { */
	ja	.L_skip_item_invalid_opcode
	mov	eax, eax
	mov	rax, QWORD PTR skip_item_dispatch_table[0+rax*8]
	jmp	rax
	.section	.rodata
	.align 8
	.align 4
/* Jump table for skip_item() switch dispatch. */
skip_item_dispatch_table:
	.quad	.L_skip_item_invalid_opcode
	.quad	.L_skip_item_case_call
	.quad	.L_skip_item_case_read_literal
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_group
	.quad	.L_skip_item_case_single_word_opcode
	.quad	.L_skip_item_case_star
	.quad	.L_skip_item_case_output
	.quad	.L_skip_item_case_output
	.text
.L_skip_item_case_call:
	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 2; */
	add	rax, 16
	jmp	.L_skip_item_done
.L_skip_item_case_read_literal:
	mov	rax, QWORD PTR [rbp-24]                                 /* return after_inline_string(pc); */
	mov	rdi, rax
	call	after_inline_string
	jmp	.L_skip_item_done
.L_skip_item_case_single_word_opcode:
	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_skip_item_done
.L_skip_item_case_group:
	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_to_end_exp1(pc + 1); */
	add	rax, 8
	mov	rdi, rax
	call	skip_to_end_exp1
	jmp	.L_skip_item_done
.L_skip_item_case_star:
	mov	rax, QWORD PTR [rbp-24]                                 /* const Word *next = skip_item(pc + 1); */
	add	rax, 8
	mov	rdi, rax
	call	skip_item
	mov	QWORD PTR [rbp-8], rax
	mov	rax, QWORD PTR [rbp-8]                                  /* if ((int)*next != OP_END_STAR) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 18                                                 /* if ((int)*next != OP_END_STAR) { */
	je	.L_skip_item_star_end_marker_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "missing OP_END_STAR\n"); */
	mov	rcx, rax
	mov	edx, 20
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_missing_op_end_star
	call	fwrite
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_skip_item_star_end_marker_ok:
	mov	rax, QWORD PTR [rbp-8]                                  /* return next + 1; */
	add	rax, 8
	jmp	.L_skip_item_done
.L_skip_item_case_output:
	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_output(pc + 1); */
	add	rax, 8
	mov	rdi, rax
	call	skip_output
	jmp	.L_skip_item_done
.L_skip_item_invalid_opcode:
	mov	rax, QWORD PTR [rbp-24]                                 /* fprintf(stderr, "invalid item opcode %llu while skipping\n", (unsigned long long)*pc); */
	mov	rdx, QWORD PTR [rax]
	mov	rax, QWORD PTR stderr[rip]
	mov	esi, OFFSET FLAT:fmt_invalid_item_opcode_while_skipping
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_skip_item_done:
	leave                                                           /* } */
	ret
	.size	skip_item, .-skip_item
	.type	skip_exp2, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *skip_exp2(const uint64_t *pc) */
/* */
/* Skip one full sequence until OP_END_EXP2, then return the word after it. */
/* ---------------------------------------------------------------------- */
skip_exp2:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	QWORD PTR [rbp-8], rdi
	jmp	.L_skip_exp2_loop_test                                  /* while ((int)*pc != OP_END_EXP2) { */
.L_skip_exp2_loop_body:
	mov	rax, QWORD PTR [rbp-8]                                  /* pc = skip_item(pc); */
	mov	rdi, rax
	call	skip_item
	mov	QWORD PTR [rbp-8], rax
.L_skip_exp2_loop_test:
	mov	rax, QWORD PTR [rbp-8]                                  /* while ((int)*pc != OP_END_EXP2) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 19                                                 /* while ((int)*pc != OP_END_EXP2) { */
	jne	.L_skip_exp2_loop_body
	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */
	add	rax, 8
	leave                                                           /* } */
	ret
	.size	skip_exp2, .-skip_exp2
	.type	skip_to_end_exp1, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *skip_to_end_exp1(const uint64_t *pc) */
/* */
/* Skip every alternative in an exp1 block until OP_END_EXP1. */
/* Used mainly for: */
/* - skipping a grouped sub-expression structurally */
/* - skipping remaining alternatives after one alternative matched */
/* ---------------------------------------------------------------------- */
skip_to_end_exp1:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	QWORD PTR [rbp-8], rdi
.L_skip_to_end_exp1_loop:
	mov	rax, QWORD PTR [rbp-8]                                  /* if ((int)*pc == OP_END_EXP1) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 20                                                 /* if ((int)*pc == OP_END_EXP1) { */
	jne	.L_skip_to_end_exp1_skip_one_branch
	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */
	add	rax, 8
	jmp	.L_skip_to_end_exp1_done
.L_skip_to_end_exp1_skip_one_branch:
	mov	rax, QWORD PTR [rbp-8]                                  /* pc = skip_exp2(pc); */
	mov	rdi, rax
	call	skip_exp2
	mov	QWORD PTR [rbp-8], rax
	jmp	.L_skip_to_end_exp1_loop                                /* if ((int)*pc == OP_END_EXP1) { */
.L_skip_to_end_exp1_done:
	leave                                                           /* } */
	ret
	.size	skip_to_end_exp1, .-skip_to_end_exp1
	.section	.rodata
fmt_invalid_output_opcode:
	.string	"invalid output opcode %llu\n"
	.text
	.type	execute_output, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *execute_output(const uint64_t *pc, int newline_after) */
/* */
/* Interpret one output item: */
/* OP_ARG_LABEL_A  -> emit_label_a() */
/* OP_ARG_LABEL_B  -> emit_label_b() */
/* OP_ARG_TOKEN    -> emit_token() */
/* OP_ARG_TEXT     -> emit(inline text) */
/* */
/* Stop at OP_END_OUTPUT.  If newline_after is nonzero, emit a final newline. */
/* ---------------------------------------------------------------------- */
execute_output:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 16
	mov	QWORD PTR [rbp-8], rdi
	mov	DWORD PTR [rbp-12], esi
.L_execute_output_loop:
	mov	rax, QWORD PTR [rbp-8]                                  /* switch ((int)*pc) { */
	mov	rax, QWORD PTR [rax]
	sub	eax, 13                                                 /* switch ((int)*pc) { */
	cmp	eax, 4
	ja	.L_execute_output_invalid_opcode
	mov	eax, eax
	mov	rax, QWORD PTR execute_output_dispatch_table[0+rax*8]
	jmp	rax
	.section	.rodata
	.align 8
	.align 4
/* Jump table for execute_output() switch dispatch. */
execute_output_dispatch_table:
	.quad	.L_execute_output_case_end_marker
	.quad	.L_execute_output_case_label_a
	.quad	.L_execute_output_case_label_b
	.quad	.L_execute_output_case_token
	.quad	.L_execute_output_case_inline_text
	.text
.L_execute_output_case_end_marker:
	cmp	DWORD PTR [rbp-12], 0                                   /* if (newline_after) { */
	je	.L_execute_output_after_optional_newline
	call	emit_newline                                            /* emit_newline(); */
.L_execute_output_after_optional_newline:
	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_output_done
.L_execute_output_case_label_a:
	call	emit_label_a                                            /* emit_label_a(); */
	add	QWORD PTR [rbp-8], 8                                    /* pc++; */
	jmp	.L_execute_output_next_item                             /* break; */
.L_execute_output_case_label_b:
	call	emit_label_b                                            /* emit_label_b(); */
	add	QWORD PTR [rbp-8], 8                                    /* pc++; */
	jmp	.L_execute_output_next_item                             /* break; */
.L_execute_output_case_token:
	call	emit_token                                              /* emit_token(); */
	add	QWORD PTR [rbp-8], 8                                    /* pc++; */
	jmp	.L_execute_output_next_item                             /* break; */
.L_execute_output_case_inline_text:
	mov	rax, QWORD PTR [rbp-8]                                  /* emit((const char *)(pc + 1)); */
	add	rax, 8
	mov	rdi, rax                                                /* emit((const char *)(pc + 1)); */
	call	emit
	mov	rax, QWORD PTR [rbp-8]                                  /* pc = after_inline_string(pc); */
	mov	rdi, rax
	call	after_inline_string
	mov	QWORD PTR [rbp-8], rax
	jmp	.L_execute_output_next_item                             /* break; */
.L_execute_output_invalid_opcode:
	mov	rax, QWORD PTR [rbp-8]                                  /* fprintf(stderr, "invalid output opcode %llu\n", (unsigned long long)*pc); */
	mov	rdx, QWORD PTR [rax]
	mov	rax, QWORD PTR stderr[rip]
	mov	esi, OFFSET FLAT:fmt_invalid_output_opcode
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_execute_output_next_item:
	jmp	.L_execute_output_loop                                  /* switch ((int)*pc) { */
.L_execute_output_done:
	leave                                                           /* } */
	ret
	.size	execute_output, .-execute_output
	.section	.rodata
fmt_invalid_parse_opcode:
	.string	"invalid parse opcode %llu\n"
	.text
	.type	execute_parse_item, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *execute_parse_item(const uint64_t *pc) */
/* */
/* Execute one parser item and return the address of the next item */
/* in the current rule table. */
/* */
/* Important cases: */
/* OP_CALL         recurse into another rule's exp1 stream */
/* OP_GROUP        recurse into an inline nested exp1 stream */
/* OP_STAR         repeatedly execute one item until it fails; */
/* restore the final failing input position; */
/* then report success and continue after OP_END_STAR */
/* ---------------------------------------------------------------------- */
execute_parse_item:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 48
	mov	QWORD PTR [rbp-40], rdi
	mov	rax, QWORD PTR [rbp-40]                                 /* switch ((int)*pc) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 10                                                 /* switch ((int)*pc) { */
	ja	.L_execute_parse_item_invalid_opcode
	mov	eax, eax
	mov	rax, QWORD PTR execute_parse_item_dispatch_table[0+rax*8]
	jmp	rax
	.section	.rodata
	.align 8
	.align 4
/* Jump table for execute_parse_item() switch dispatch. */
execute_parse_item_dispatch_table:
	.quad	.L_execute_parse_item_invalid_opcode
	.quad	.L_execute_parse_item_case_call
	.quad	.L_execute_parse_item_case_read_literal
	.quad	.L_execute_parse_item_case_read_id
	.quad	.L_execute_parse_item_case_read_number
	.quad	.L_execute_parse_item_case_read_string
	.quad	.L_execute_parse_item_case_indent_plus
	.quad	.L_execute_parse_item_case_indent_minus
	.quad	.L_execute_parse_item_case_group
	.quad	.L_execute_parse_item_case_set_flag
	.quad	.L_execute_parse_item_case_star
	.text
.L_execute_parse_item_case_call:
	mov	rax, QWORD PTR [rbp-40]                                 /* parse_exp1((const Word *)pc[1]); */
	add	rax, 8
	mov	rax, QWORD PTR [rax]
	mov	rdi, rax                                                /* parse_exp1((const Word *)pc[1]); */
	call	parse_exp1
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 2; */
	add	rax, 16
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_read_literal:
	mov	rax, QWORD PTR [rbp-40]                                 /* read_literal((const char *)(pc + 1)); */
	add	rax, 8
	mov	rdi, rax                                                /* read_literal((const char *)(pc + 1)); */
	call	read_literal
	mov	rax, QWORD PTR [rbp-40]                                 /* return after_inline_string(pc); */
	mov	rdi, rax
	call	after_inline_string
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_read_id:
	call	read_id                                                 /* read_id(); */
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_read_number:
	call	read_number                                             /* read_number(); */
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_read_string:
	call	read_string                                             /* read_string(); */
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_indent_plus:
	mov	eax, DWORD PTR current_indent_columns[rip]              /* current_indent_columns += 2; */
	add	eax, 2
	mov	DWORD PTR current_indent_columns[rip], eax
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_indent_minus:
	mov	eax, DWORD PTR current_indent_columns[rip]              /* current_indent_columns -= 2; */
	sub	eax, 2
	mov	DWORD PTR current_indent_columns[rip], eax
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_group:
	mov	rax, QWORD PTR [rbp-40]                                 /* return parse_exp1(pc + 1); */
	add	rax, 8
	mov	rdi, rax
	call	parse_exp1
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_set_flag:
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_case_star:
	mov	rax, QWORD PTR [rbp-40]                                 /* const Word *item_pc = pc + 1; */
	add	rax, 8
	mov	QWORD PTR [rbp-8], rax
	mov	rax, QWORD PTR [rbp-8]                                  /* const Word *after_item = skip_item(item_pc); */
	mov	rdi, rax
	call	skip_item
	mov	QWORD PTR [rbp-16], rax
	mov	rax, QWORD PTR [rbp-16]                                 /* if ((int)*after_item != OP_END_STAR) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 18                                                 /* if ((int)*after_item != OP_END_STAR) { */
	je	.L_execute_parse_item_star_loop
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "missing OP_END_STAR\n"); */
	mov	rcx, rax
	mov	edx, 20
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_missing_op_end_star
	call	fwrite
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_execute_parse_item_star_loop:
	mov	eax, DWORD PTR input_index[rip]                         /* save_p = input_index; */
	mov	DWORD PTR [rbp-20], eax
	mov	eax, DWORD PTR current_input_line[rip]                  /* save_line = current_input_line; */
	mov	DWORD PTR [rbp-24], eax
	mov	rax, QWORD PTR [rbp-8]                                  /* (void)execute_parse_item(item_pc); */
	mov	rdi, rax
	call	execute_parse_item
	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (parse_success_flag) { */
	test	eax, eax                                                /* if (parse_success_flag) { */
	jne	.L_execute_parse_item_star_repeat
	mov	eax, DWORD PTR [rbp-20]                                 /* input_index = save_p; */
	mov	DWORD PTR input_index[rip], eax
	mov	eax, DWORD PTR [rbp-24]                                 /* current_input_line = save_line; */
	mov	DWORD PTR current_input_line[rip], eax
	nop                                                             /* break; */
	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */
	mov	rax, QWORD PTR [rbp-16]                                 /* return after_item + 1; */
	add	rax, 8
	jmp	.L_execute_parse_item_done
.L_execute_parse_item_star_repeat:
	nop                                                             /* continue; */
	jmp	.L_execute_parse_item_star_loop                         /* save_p = input_index; */
.L_execute_parse_item_invalid_opcode:
	mov	rax, QWORD PTR [rbp-40]                                 /* fprintf(stderr, "invalid parse opcode %llu\n", (unsigned long long)*pc); */
	mov	rdx, QWORD PTR [rax]
	mov	rax, QWORD PTR stderr[rip]
	mov	esi, OFFSET FLAT:fmt_invalid_parse_opcode
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	mov	edi, 1                                                  /* exit(1); */
	call	exit
.L_execute_parse_item_done:
	leave                                                           /* } */
	ret
	.size	execute_parse_item, .-execute_parse_item
	.type	parse_exp2, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *parse_exp2(const uint64_t *pc) */
/* */
/* Parse one sequence. */
/* */
/* Meta II rule: */
/* - if the first parse item fails, the whole sequence fails quietly */
/* - once the first parse item has succeeded, later parse failures are */
/* committed errors (handled by maybe_error()) */
/* */
/* Output items may appear anywhere in the sequence and are executed */
/* immediately. */
/* ---------------------------------------------------------------------- */
parse_exp2:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	QWORD PTR [rbp-24], rdi
	mov	DWORD PTR [rbp-4], 1                                    /* int first = 1; */
	mov	eax, DWORD PTR input_index[rip]                         /* int save_p = input_index; */
	mov	DWORD PTR [rbp-8], eax
	mov	eax, DWORD PTR current_input_line[rip]                  /* int save_line = current_input_line; */
	mov	DWORD PTR [rbp-12], eax
.L_parse_exp2_loop:
	mov	rax, QWORD PTR [rbp-24]                                 /* int op = (int)*pc; */
	mov	rax, QWORD PTR [rax]
	mov	DWORD PTR [rbp-16], eax                                 /* int op = (int)*pc; */
	cmp	DWORD PTR [rbp-16], 19                                  /* if (op == OP_END_EXP2) { */
	jne	.L_parse_exp2_not_end_marker
	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_parse_exp2_done
.L_parse_exp2_not_end_marker:
	cmp	DWORD PTR [rbp-16], 11                                  /* if (op == OP_OUTPUT_NL) { */
	jne	.L_parse_exp2_not_output_nl
	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_output(pc + 1, 1); */
	add	rax, 8
	mov	esi, 1
	mov	rdi, rax
	call	execute_output
	mov	QWORD PTR [rbp-24], rax
	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */
	jmp	.L_parse_exp2_next_item                                 /* continue; */
.L_parse_exp2_not_output_nl:
	cmp	DWORD PTR [rbp-16], 12                                  /* if (op == OP_OUTPUT_INLINE) { */
	jne	.L_parse_exp2_regular_parse_item
	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_output(pc + 1, 0); */
	add	rax, 8
	mov	esi, 0
	mov	rdi, rax
	call	execute_output
	mov	QWORD PTR [rbp-24], rax
	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */
	jmp	.L_parse_exp2_next_item                                 /* continue; */
.L_parse_exp2_regular_parse_item:
	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_parse_item(pc); */
	mov	rdi, rax
	call	execute_parse_item
	mov	QWORD PTR [rbp-24], rax
	cmp	DWORD PTR [rbp-4], 0                                    /* if (first) { */
	je	.L_parse_exp2_check_later_item
	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (!parse_success_flag) { */
	test	eax, eax                                                /* if (!parse_success_flag) { */
	jne	.L_parse_exp2_first_item_succeeded
	mov	eax, DWORD PTR [rbp-8]                                  /* input_index = save_p; */
	mov	DWORD PTR input_index[rip], eax
	mov	eax, DWORD PTR [rbp-12]                                 /* current_input_line = save_line; */
	mov	DWORD PTR current_input_line[rip], eax
	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_exp2(pc); */
	mov	rdi, rax
	call	skip_exp2
	jmp	.L_parse_exp2_done
.L_parse_exp2_first_item_succeeded:
	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */
	jmp	.L_parse_exp2_loop
.L_parse_exp2_check_later_item:
	call	maybe_error                                             /* maybe_error(); */
.L_parse_exp2_next_item:
	jmp	.L_parse_exp2_loop                                      /* for (;;) { */
.L_parse_exp2_done:
	leave                                                           /* } */
	ret
	.size	parse_exp2, .-parse_exp2
	.type	parse_exp1, @function

/* ---------------------------------------------------------------------- */
/* const uint64_t *parse_exp1(const uint64_t *pc) */
/* */
/* Parse an alternation: exp2 | exp2 | exp2 ... */
/* */
/* For each alternative: */
/* 1. save input position and line number */
/* 2. try parse_exp2() */
/* 3. if it succeeds, skip the remaining alternatives and return */
/* 4. if it fails, restore saved state and try the next alternative */
/* ---------------------------------------------------------------------- */
parse_exp1:
	push	rbp
	mov	rbp, rsp
	sub	rsp, 32
	mov	QWORD PTR [rbp-24], rdi
.L_parse_exp1_try_next_alternative:
	mov	eax, DWORD PTR input_index[rip]                         /* int alt_p = input_index; */
	mov	DWORD PTR [rbp-4], eax
	mov	eax, DWORD PTR current_input_line[rip]                  /* int alt_line = current_input_line; */
	mov	DWORD PTR [rbp-8], eax
	mov	rax, QWORD PTR [rbp-24]                                 /* pc = parse_exp2(pc); */
	mov	rdi, rax
	call	parse_exp2
	mov	QWORD PTR [rbp-24], rax
	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (parse_success_flag) { */
	test	eax, eax                                                /* if (parse_success_flag) { */
	je	.L_parse_exp1_alternative_failed
	jmp	.L_parse_exp1_skip_remaining_alternatives_test          /* while ((int)*pc != OP_END_EXP1) { */
.L_parse_exp1_skip_remaining_alternatives_body:
	mov	rax, QWORD PTR [rbp-24]                                 /* pc = skip_exp2(pc); */
	mov	rdi, rax
	call	skip_exp2
	mov	QWORD PTR [rbp-24], rax
.L_parse_exp1_skip_remaining_alternatives_test:
	mov	rax, QWORD PTR [rbp-24]                                 /* while ((int)*pc != OP_END_EXP1) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 20                                                 /* while ((int)*pc != OP_END_EXP1) { */
	jne	.L_parse_exp1_skip_remaining_alternatives_body
	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */
	add	rax, 8
	jmp	.L_parse_exp1_done
.L_parse_exp1_alternative_failed:
	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = alt_p; */
	mov	DWORD PTR input_index[rip], eax
	mov	eax, DWORD PTR [rbp-8]                                  /* current_input_line = alt_line; */
	mov	DWORD PTR current_input_line[rip], eax
	mov	rax, QWORD PTR [rbp-24]                                 /* if ((int)*pc == OP_END_EXP1) { */
	mov	rax, QWORD PTR [rax]
	cmp	eax, 20                                                 /* if ((int)*pc == OP_END_EXP1) { */
	jne	.L_parse_exp1_try_next_alternative
	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */
	add	rax, 8
.L_parse_exp1_done:
	leave                                                           /* } */
	ret
	.size	parse_exp1, .-parse_exp1
	.section	.rodata
	.align 8
msg_usage:
	.string	"usage: meta2-asm <input> <output>\n"
mode_read_text:
	.string	"r"
msg_invalid_input_file:
	.string	"invalid input file\n"
mode_write_text:
	.string	"w"
msg_invalid_output_file:
	.string	"invalid output file\n"
msg_failed_to_seek_input_file:
	.string	"failed to seek input file\n"
	.align 8
msg_failed_to_determine_input_size:
	.string	"failed to determine input size\n"
msg_failed_to_rewind_input_file:
	.string	"failed to rewind input file\n"
	.align 8
msg_out_of_memory_while_reading_input:
	.string	"out of memory while reading input\n"
msg_failed_to_read_input_file:
	.string	"failed to read input file\n"
	.align 8
msg_out_of_memory_while_preparing_token:
	.string	"out of memory while preparing token buffer\n"
fmt_fully_parsed_chars:
	.string	"Fully parsed %d characters.\n"
fmt_partial_parse_chars:
	.string	"%d/%zu characters processed\n"
	.text
	.globl	main
	.type	main, @function

/* ---------------------------------------------------------------------- */
/* int main(int argc, char **argv) */
/* */
/* Driver for the generated compiler: */
/* 1. open input and output files */
/* 2. read the whole input file into memory */
/* 3. initialize an empty token buffer */
/* 4. interpret the start rule through parse_exp1(main_rule_ptr) */
/* 5. verify that the whole input was consumed */
/* ---------------------------------------------------------------------- */
main:
	push	rbp
	mov	rbp, rsp
	push	rbx
	sub	rsp, 40
	mov	DWORD PTR [rbp-36], edi
	mov	QWORD PTR [rbp-48], rsi
	cmp	DWORD PTR [rbp-36], 2                                   /* if (argc < 3) { */
	jg	.L_main_have_enough_arguments
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "usage: meta2-asm <input> <output>\n"); */
	mov	rcx, rax
	mov	edx, 34
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_usage
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_have_enough_arguments:
	mov	rax, QWORD PTR [rbp-48]                                 /* input = fopen(argv[1], "r"); */
	add	rax, 8
	mov	rax, QWORD PTR [rax]                                    /* input = fopen(argv[1], "r"); */
	mov	esi, OFFSET FLAT:mode_read_text
	mov	rdi, rax
	call	fopen
	mov	QWORD PTR [rbp-24], rax
	cmp	QWORD PTR [rbp-24], 0                                   /* if (!input) { */
	jne	.L_main_input_open_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "invalid input file\n"); */
	mov	rcx, rax
	mov	edx, 19
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_invalid_input_file
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_input_open_ok:
	mov	rax, QWORD PTR [rbp-48]                                 /* output_file_name = argv[2]; */
	mov	rax, QWORD PTR [rax+16]
	mov	QWORD PTR output_file_name[rip], rax
	mov	rax, QWORD PTR output_file_name[rip]                    /* output_stream = fopen(output_file_name, "w"); */
	mov	esi, OFFSET FLAT:mode_write_text
	mov	rdi, rax
	call	fopen
	mov	QWORD PTR output_stream[rip], rax                       /* output_stream = fopen(output_file_name, "w"); */
	mov	rax, QWORD PTR output_stream[rip]                       /* if (!output_stream) { */
	test	rax, rax                                                /* if (!output_stream) { */
	jne	.L_main_output_open_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "invalid output file\n"); */
	mov	rcx, rax
	mov	edx, 20
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_invalid_output_file
	call	fwrite
	mov	rax, QWORD PTR [rbp-24]                                 /* fclose(input); */
	mov	rdi, rax
	call	fclose
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_output_open_ok:
	mov	rax, QWORD PTR [rbp-24]                                 /* if (fseek(input, 0, SEEK_END) != 0) { */
	mov	edx, 2
	mov	esi, 0
	mov	rdi, rax
	call	fseek
	test	eax, eax                                                /* if (fseek(input, 0, SEEK_END) != 0) { */
	je	.L_main_seek_to_end_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "failed to seek input file\n"); */
	mov	rcx, rax
	mov	edx, 26
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_failed_to_seek_input_file
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_seek_to_end_ok:
	mov	rax, QWORD PTR [rbp-24]                                 /* length = ftell(input); */
	mov	rdi, rax
	call	ftell
	mov	QWORD PTR [rbp-32], rax
	cmp	QWORD PTR [rbp-32], 0                                   /* if (length < 0) { */
	jns	.L_main_have_input_length
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "failed to determine input size\n"); */
	mov	rcx, rax
	mov	edx, 31
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_failed_to_determine_input_size
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_have_input_length:
	mov	rax, QWORD PTR [rbp-24]                                 /* if (fseek(input, 0, SEEK_SET) != 0) { */
	mov	edx, 0
	mov	esi, 0
	mov	rdi, rax
	call	fseek
	test	eax, eax                                                /* if (fseek(input, 0, SEEK_SET) != 0) { */
	je	.L_main_rewind_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "failed to rewind input file\n"); */
	mov	rcx, rax
	mov	edx, 28
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_failed_to_rewind_input_file
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_rewind_ok:
	mov	rax, QWORD PTR [rbp-32]                                 /* input_text = (char *)malloc((size_t)length + 1); */
	add	rax, 1                                                  /* input_text = (char *)malloc((size_t)length + 1); */
	mov	rdi, rax
	call	malloc
	mov	QWORD PTR input_text[rip], rax                          /* input_text = (char *)malloc((size_t)length + 1); */
	mov	rax, QWORD PTR input_text[rip]                          /* if (!input_text) { */
	test	rax, rax                                                /* if (!input_text) { */
	jne	.L_main_input_buffer_alloc_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "out of memory while reading input\n"); */
	mov	rcx, rax
	mov	edx, 34
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_out_of_memory_while_reading_input
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_input_buffer_alloc_ok:
	mov	rdx, QWORD PTR [rbp-32]                                 /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */
	mov	rax, QWORD PTR input_text[rip]
	mov	rcx, QWORD PTR [rbp-24]
	mov	esi, 1
	mov	rdi, rax
	call	fread
	mov	rdx, rax
	mov	rax, QWORD PTR [rbp-32]                                 /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */
	cmp	rdx, rax                                                /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */
	je	.L_main_input_read_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "failed to read input file\n"); */
	mov	rcx, rax
	mov	edx, 26
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_failed_to_read_input_file
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_input_read_ok:
	mov	rdx, QWORD PTR input_text[rip]                          /* input_text[length] = 0; */
	mov	rax, QWORD PTR [rbp-32]
	add	rax, rdx
	mov	BYTE PTR [rax], 0                                       /* input_text[length] = 0; */
	mov	rax, QWORD PTR [rbp-24]                                 /* fclose(input); */
	mov	rdi, rax
	call	fclose
	mov	edi, 1                                                  /* current_token_text = (char *)malloc(1); */
	call	malloc
	mov	QWORD PTR current_token_text[rip], rax                  /* current_token_text = (char *)malloc(1); */
	mov	rax, QWORD PTR current_token_text[rip]                  /* if (!current_token_text) { */
	test	rax, rax                                                /* if (!current_token_text) { */
	jne	.L_main_token_buffer_alloc_ok
	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, "out of memory while preparing token buffer\n"); */
	mov	rcx, rax
	mov	edx, 43
	mov	esi, 1
	mov	edi, OFFSET FLAT:msg_out_of_memory_while_preparing_token
	call	fwrite
	mov	eax, 1                                                  /* return 1; */
	jmp	.L_main_return
.L_main_token_buffer_alloc_ok:
	mov	rax, QWORD PTR current_token_text[rip]                  /* current_token_text[0] = 0; */
	mov	BYTE PTR [rax], 0                                       /* current_token_text[0] = 0; */
	mov	rax, QWORD PTR main_rule_ptr[rip]                       /* parse_exp1(main_rule_ptr); */
	mov	rdi, rax
	call	parse_exp1
	call	skip_whitespace                                         /* skip_whitespace(); */
	mov	eax, DWORD PTR input_index[rip]                         /* if ((size_t)input_index == strlen(input_text)) { */
	movsx	rbx, eax
	mov	rax, QWORD PTR input_text[rip]                          /* if ((size_t)input_index == strlen(input_text)) { */
	mov	rdi, rax
	call	strlen
	cmp	rbx, rax                                                /* if ((size_t)input_index == strlen(input_text)) { */
	jne	.L_main_not_fully_parsed
	mov	edx, DWORD PTR input_index[rip]                         /* fprintf(stdout, "Fully parsed %d characters.\n", input_index); */
	mov	rax, QWORD PTR stdout[rip]
	mov	esi, OFFSET FLAT:fmt_fully_parsed_chars
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
	jmp	.L_main_cleanup_and_return_success
.L_main_not_fully_parsed:
	mov	rax, QWORD PTR input_text[rip]                          /* fprintf(stderr, "%d/%zu characters processed\n", input_index, strlen(input_text)); */
	mov	rdi, rax
	call	strlen
	mov	rcx, rax
	mov	edx, DWORD PTR input_index[rip]                         /* fprintf(stderr, "%d/%zu characters processed\n", input_index, strlen(input_text)); */
	mov	rax, QWORD PTR stderr[rip]
	mov	esi, OFFSET FLAT:fmt_partial_parse_chars
	mov	rdi, rax
	mov	eax, 0
	call	fprintf
.L_main_cleanup_and_return_success:
	mov	rax, QWORD PTR output_stream[rip]                       /* fclose(output_stream); */
	mov	rdi, rax
	call	fclose
	mov	rax, QWORD PTR input_text[rip]                          /* free(input_text); */
	mov	rdi, rax
	call	free
	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */
	mov	rdi, rax
	call	free
	mov	eax, 0                                                  /* return 0; */
.L_main_return:
	mov	rbx, QWORD PTR [rbp-8]                                  /* } */
	leave
	ret
	.size	main, .-main
	.ident	"GCC: (Debian 14.2.0-19) 14.2.0"
	.section	.note.GNU-stack,"",@progbits
.section .rodata
  .balign 8
.globl main_rule_ptr
main_rule_ptr:
  .quad rule_program
  .balign 8
rule_arg:
  .quad OP_READ_LITERAL
  .asciz "*1"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_ARG_LABEL_A"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz "*2"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_ARG_LABEL_B"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz "*"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_ARG_TOKEN"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_STRING
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_ARG_TEXT"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .asciz "
  .balign 8
  .quad OP_ARG_TOKEN
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .balign 8"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_output:
  .quad OP_READ_LITERAL
  .asciz "{"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_OUTPUT_NL"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_STAR
  .quad OP_CALL
  .quad rule_arg
  .quad OP_END_STAR
  .quad OP_READ_LITERAL
  .asciz "}"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_END_OUTPUT"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz "<"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_OUTPUT_INLINE"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_STAR
  .quad OP_CALL
  .quad rule_arg
  .quad OP_END_STAR
  .quad OP_READ_LITERAL
  .asciz ">"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_END_OUTPUT"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_exp3:
  .quad OP_READ_ID
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_CALL"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad rule_"
  .balign 8
  .quad OP_ARG_TOKEN
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_STRING
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_READ_LITERAL"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .asciz "
  .balign 8
  .quad OP_ARG_TOKEN
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .balign 8"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".id"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_READ_ID"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".number"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_READ_NUMBER"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".string"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_READ_STRING"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".lm+"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_INDENT_PLUS"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".lm-"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_INDENT_MINUS"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz "("
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_GROUP"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_CALL
  .quad rule_exp1
  .quad OP_READ_LITERAL
  .asciz ")"
  .balign 8
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz ".e"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_SET_FLAG"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_READ_LITERAL
  .asciz "$"
  .balign 8
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_STAR"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_CALL
  .quad rule_exp3
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_END_STAR"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_exp2:
  .quad OP_GROUP
  .quad OP_CALL
  .quad rule_exp3
  .quad OP_END_EXP2
  .quad OP_CALL
  .quad rule_output
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .quad OP_STAR
  .quad OP_GROUP
  .quad OP_CALL
  .quad rule_exp3
  .quad OP_END_EXP2
  .quad OP_CALL
  .quad rule_output
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .quad OP_END_STAR
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_END_EXP2"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_exp1:
  .quad OP_CALL
  .quad rule_exp2
  .quad OP_STAR
  .quad OP_GROUP
  .quad OP_READ_LITERAL
  .asciz "|"
  .balign 8
  .quad OP_CALL
  .quad rule_exp2
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .quad OP_END_STAR
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad OP_END_EXP1"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_comment:
  .quad OP_READ_LITERAL
  .asciz "["
  .balign 8
  .quad OP_READ_STRING
  .quad OP_READ_LITERAL
  .asciz "]"
  .balign 8
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_stat:
  .quad OP_READ_ID
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .balign 8"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "rule_"
  .balign 8
  .quad OP_ARG_TOKEN
  .quad OP_ARG_TEXT
  .asciz ":"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_READ_LITERAL
  .asciz "="
  .balign 8
  .quad OP_CALL
  .quad rule_exp1
  .quad OP_READ_LITERAL
  .asciz ";"
  .balign 8
  .quad OP_END_EXP2
  .quad OP_CALL
  .quad rule_comment
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_declist:
  .quad OP_READ_LITERAL
  .asciz "["
  .balign 8
  .quad OP_STAR
  .quad OP_GROUP
  .quad OP_READ_ID
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .quad OP_END_STAR
  .quad OP_READ_LITERAL
  .asciz "]"
  .balign 8
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_support:
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz ".intel_syntax noprefix\n\n/* Opcode numbers stored in the generated rule tables. */\n/* They are shared by the rule encoder below and the interpreter runtime here. */\n.equ OP_CALL, 1\n.equ OP_READ_LITERAL, 2\n.equ OP_READ_ID, 3\n.equ OP_READ_NUMBER, 4\n.equ OP_READ_STRING, 5\n.equ OP_INDENT_PLUS, 6\n.equ OP_INDENT_MINUS, 7\n.equ OP_GROUP, 8\n.equ OP_SET_FLAG, 9\n.equ OP_STAR, 10\n.equ OP_OUTPUT_NL, 11\n.equ OP_OUTPUT_INLINE, 12\n.equ OP_END_OUTPUT, 13\n.equ OP_ARG_LABEL_A, 14\n.equ OP_ARG_LABEL_B, 15\n.equ OP_ARG_TOKEN, 16\n.equ OP_ARG_TEXT, 17\n.equ OP_END_STAR, 18\n.equ OP_END_EXP2, 19\n.equ OP_END_EXP1, 20\n\n/* ---------------------------------------------------------------------- */\n/* Meta II self-hosting runtime for the assembler backend */\n/* */\n/* This file is emitted verbatim by meta2-asm.txt. */\n/* */\n/* Syntax: */\n/* GAS / GNU as, Intel syntax */\n/* */\n/* ABI: */\n/* System V AMD64 */\n/* Integer / pointer arguments arrive in: */\n/* rdi, rsi, rdx, rcx, r8, r9 */\n/* Integer / pointer return value leaves in: */\n/* rax */\n/* */\n/* Reading hints for someone coming from a simpler assembler (for example Z80): */\n/* - \"symbol[rip]\" means: access a global variable near the current instruction. */\n/* - \"DWORD PTR\" means 32-bit memory access, \"QWORD PTR\" means 64-bit. */\n/* - Most functions below use a simple stack frame with rbp as a fixed base. */\n/* - The parser itself is table-driven: */\n/* each grammar rule is an array of 64-bit words (opcodes + operands), */\n/* and parse_exp1 / parse_exp2 interpret those tables. */\n/* */\n/* High-level runtime state: */\n/* output_file_name         char *  argv[2], used if we must delete partial output */\n/* input_text               char *  entire input file in memory */\n/* current_token_text       char *  latest matched token */\n/* output_stream            FILE *  generated assembly is written here */\n/* auto_label_a_counter     int     counter for Meta\'s *1 labels */\n/* auto_label_b_counter     int     counter for Meta\'s *2 labels */\n/* pending_label_mask       int     bit 0 controls A-label advance, bit 1 B-label */\n/* input_index              int     current position in input_text */\n/* parse_success_flag       int     last parse result: 0 = fail, nonzero = success */\n/* current_indent_columns   int     current indentation for emitted text */\n/* at_start_of_line         int     whether the next emit() should indent */\n/* current_input_line       int     line counter for diagnostics */\n/* ---------------------------------------------------------------------- */\n	.file	\"meta2_runtime.c\"\n	.intel_syntax noprefix\n	.text\n\n/* Global parser / emitter state ------------------------------------------------ */\n	.local	output_file_name\n	.comm	output_file_name,8,8\n	.local	input_text\n	.comm	input_text,8,8\n	.local	current_token_text\n	.comm	current_token_text,8,8\n	.local	output_stream\n	.comm	output_stream,8,8\n	.local	auto_label_a_counter\n	.comm	auto_label_a_counter,4,4\n	.local	auto_label_b_counter\n	.comm	auto_label_b_counter,4,4\n	.data\n	.align 4\n	.type	pending_label_mask, @object\n	.size	pending_label_mask, 4\npending_label_mask:\n	.long	3\n	.local	input_index\n	.comm	input_index,4,4\n	.local	parse_success_flag\n	.comm	parse_success_flag,4,4\n	.local	current_indent_columns\n	.comm	current_indent_columns,4,4\n	.local	at_start_of_line\n	.comm	at_start_of_line,4,4\n	.align 4\n	.type	current_input_line, @object\n	.size	current_input_line, 4\ncurrent_input_line:\n	.long	1\n	.text\n	.type	skip_whitespace, @function\n\n/* ---------------------------------------------------------------------- */\n/* void skip_whitespace(void) */\n/* */\n/* Advance input_index while the current input byte is classified as */\n/* whitespace by libc\'s ctype table. */\n/* */\n/* Side effects: */\n/* - increments current_input_line for every \'\\n\' skipped */\n/* - leaves input_index at the first non-whitespace byte */\n/* ---------------------------------------------------------------------- */\nskip_whitespace:\n	push	rbp\n	mov	rbp, rsp\n	jmp	.L_skip_whitespace_loop_test                            /* while (isspace((unsigned char)input_text[input_index])) { */\n.L_skip_whitespace_consume_one_char:\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == \'\\n\') { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 10                                                  /* if (input_text[input_index] == \'\\n\') { */\n	jne	.L_skip_whitespace_advance_index_only\n	mov	eax, DWORD PTR current_input_line[rip]                  /* current_input_line++; */\n	add	eax, 1\n	mov	DWORD PTR current_input_line[rip], eax\n.L_skip_whitespace_advance_index_only:\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n.L_skip_whitespace_loop_test:\n	call	__ctype_b_loc                                           /* while (isspace((unsigned char)input_text[input_index])) { */\n	mov	rax, QWORD PTR [rax]                                    /* while (isspace((unsigned char)input_text[input_index])) { */\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	edx, DWORD PTR input_index[rip]\n	movsx	rdx, edx\n	add	rdx, rcx\n	movzx	edx, BYTE PTR [rdx]\n	movzx	edx, dl\n	add	rdx, rdx\n	add	rax, rdx\n	movzx	eax, WORD PTR [rax]\n	movzx	eax, ax\n	and	eax, 8192\n	test	eax, eax\n	jne	.L_skip_whitespace_consume_one_char\n	nop                                                             /* } */\n	nop\n	pop	rbp\n	ret\n	.size	skip_whitespace, .-skip_whitespace\n	.section	.rodata\n	.align 8\nmsg_out_of_memory_allocating_token:\n	.string	\"out of memory while allocating token\\n\"\n	.text\n	.type	make_token, @function\n\n/* ---------------------------------------------------------------------- */\n/* void make_token(int start_index) */\n/* */\n/* Replace current_token_text with a fresh heap copy of: */\n/* input_text[start_index .. input_index) */\n/* ---------------------------------------------------------------------- */\nmake_token:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	DWORD PTR [rbp-20], edi\n	mov	eax, DWORD PTR input_index[rip]                         /* int length = input_index - sp; */\n	sub	eax, DWORD PTR [rbp-20]                                 /* int length = input_index - sp; */\n	mov	DWORD PTR [rbp-4], eax\n	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */\n	mov	rdi, rax\n	call	free\n	mov	eax, DWORD PTR [rbp-4]                                  /* current_token_text = (char *)malloc((size_t)length + 1); */\n	cdqe\n	add	rax, 1                                                  /* current_token_text = (char *)malloc((size_t)length + 1); */\n	mov	rdi, rax\n	call	malloc\n	mov	QWORD PTR current_token_text[rip], rax                  /* current_token_text = (char *)malloc((size_t)length + 1); */\n	mov	rax, QWORD PTR current_token_text[rip]                  /* if (!current_token_text) { */\n	test	rax, rax                                                /* if (!current_token_text) { */\n	jne	.L_make_token_allocation_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"out of memory while allocating token\\n\"); */\n	mov	rcx, rax\n	mov	edx, 37\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_out_of_memory_allocating_token\n	call	fwrite\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_make_token_allocation_ok:\n	mov	rdx, QWORD PTR current_token_text[rip]                  /* current_token_text[length] = 0; */\n	mov	eax, DWORD PTR [rbp-4]\n	cdqe\n	add	rax, rdx\n	mov	BYTE PTR [rax], 0                                       /* current_token_text[length] = 0; */\n	mov	eax, DWORD PTR [rbp-4]                                  /* memcpy(current_token_text, &input_text[sp], (size_t)length); */\n	movsx	rdx, eax\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	eax, DWORD PTR [rbp-20]\n	cdqe\n	add	rcx, rax                                                /* memcpy(current_token_text, &input_text[sp], (size_t)length); */\n	mov	rax, QWORD PTR current_token_text[rip]                  /* memcpy(current_token_text, &input_text[sp], (size_t)length); */\n	mov	rsi, rcx\n	mov	rdi, rax\n	call	memcpy\n	nop                                                             /* } */\n	leave\n	ret\n	.size	make_token, .-make_token\n	.section	.rodata\nstr_escaped_newline:\n	.string	\"\\\\n\"\nstr_escaped_double_quote:\n	.string	\"\\\\\\\"\"\nstr_escaped_single_quote:\n	.string	\"\\\\\'\"\nstr_escaped_backslash:\n	.string	\"\\\\\\\\\"\n	.text\n	.type	emit_token, @function\n\n/* ---------------------------------------------------------------------- */\n/* void emit_token(void) */\n/* */\n/* Print current_token_text to output_stream. */\n/* */\n/* If the token was originally written as a Meta string (starts with */\n/* \'\'\' or \'tilde\'), emit it as a normal assembler string literal and escape */\n/* newline, quote and backslash characters. */\n/* Otherwise print it as plain text. */\n/* ---------------------------------------------------------------------- */\nemit_token:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	rax, QWORD PTR current_token_text[rip]                  /* if (current_token_text[0] == \'\\\'\' || current_token_text[0] == \'tilde\') { */\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 39                                                  /* if (current_token_text[0] == \'\\\'\' || current_token_text[0] == \'tilde\') { */\n	je	.L_emit_token_as_quoted_string\n	mov	rax, QWORD PTR current_token_text[rip]                  /* if (current_token_text[0] == \'\\\'\' || current_token_text[0] == \'tilde\') { */\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 126                                                 /* if (current_token_text[0] == \'\\\'\' || current_token_text[0] == \'tilde\') { */\n	jne	.L_emit_token_as_plain_text\n.L_emit_token_as_quoted_string:\n	mov	rax, QWORD PTR current_token_text[rip]                  /* d = current_token_text[0]; */\n	movzx	eax, BYTE PTR [rax]                                     /* d = current_token_text[0]; */\n	mov	BYTE PTR [rbp-5], al\n	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, \"\\\"\"); */\n	mov	rsi, rax\n	mov	edi, 34\n	call	fputc\n	mov	DWORD PTR [rbp-4], 1                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n	jmp	.L_emit_token_quote_loop_test                           /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n.L_emit_token_quote_loop_body:\n	mov	rdx, QWORD PTR current_token_text[rip]                  /* switch (current_token_text[i]) { */\n	mov	eax, DWORD PTR [rbp-4]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	movsx	eax, al\n	cmp	eax, 92                                                 /* switch (current_token_text[i]) { */\n	je	.L_emit_token_case_backslash\n	cmp	eax, 92\n	jg	.L_emit_token_case_plain_char\n	cmp	eax, 39\n	je	.L_emit_token_case_single_quote\n	cmp	eax, 39\n	jg	.L_emit_token_case_plain_char\n	cmp	eax, 10\n	je	.L_emit_token_case_newline\n	cmp	eax, 34\n	je	.L_emit_token_case_double_quote\n	jmp	.L_emit_token_case_plain_char\n.L_emit_token_case_newline:\n	mov	rax, QWORD PTR output_stream[rip]                       /* case \'\\n\': fprintf(output_stream, \"\\\\n\"); break; */\n	mov	rcx, rax\n	mov	edx, 2\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:str_escaped_newline\n	call	fwrite\n	jmp	.L_emit_token_after_one_escaped_char                    /* case \'\\n\': fprintf(output_stream, \"\\\\n\"); break; */\n.L_emit_token_case_double_quote:\n	mov	rax, QWORD PTR output_stream[rip]                       /* case \'\"\':  fprintf(output_stream, \"\\\\\\\"\"); break; */\n	mov	rcx, rax\n	mov	edx, 2\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:str_escaped_double_quote\n	call	fwrite\n	jmp	.L_emit_token_after_one_escaped_char                    /* case \'\"\':  fprintf(output_stream, \"\\\\\\\"\"); break; */\n.L_emit_token_case_single_quote:\n	mov	rax, QWORD PTR output_stream[rip]                       /* case \'\\\'\': fprintf(output_stream, \"\\\\\\\'\"); break; */\n	mov	rcx, rax\n	mov	edx, 2\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:str_escaped_single_quote\n	call	fwrite\n	jmp	.L_emit_token_after_one_escaped_char                    /* case \'\\\'\': fprintf(output_stream, \"\\\\\\\'\"); break; */\n.L_emit_token_case_backslash:\n	mov	rax, QWORD PTR output_stream[rip]                       /* case \'\\\\\': fprintf(output_stream, \"\\\\\\\\\"); break; */\n	mov	rcx, rax\n	mov	edx, 2\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:str_escaped_backslash\n	call	fwrite\n	jmp	.L_emit_token_after_one_escaped_char                    /* case \'\\\\\': fprintf(output_stream, \"\\\\\\\\\"); break; */\n.L_emit_token_case_plain_char:\n	mov	rdx, QWORD PTR current_token_text[rip]                  /* default:   fprintf(output_stream, \"%c\", current_token_text[i]); break; */\n	mov	eax, DWORD PTR [rbp-4]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	movsx	eax, al                                                 /* default:   fprintf(output_stream, \"%c\", current_token_text[i]); break; */\n	mov	rdx, QWORD PTR output_stream[rip]\n	mov	rsi, rdx\n	mov	edi, eax\n	call	fputc\n	nop                                                             /* default:   fprintf(output_stream, \"%c\", current_token_text[i]); break; */\n.L_emit_token_after_one_escaped_char:\n	add	DWORD PTR [rbp-4], 1                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n.L_emit_token_quote_loop_test:\n	mov	rdx, QWORD PTR current_token_text[rip]                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n	mov	eax, DWORD PTR [rbp-4]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n	je	.L_emit_token_reached_closing_delimiter\n	mov	rdx, QWORD PTR current_token_text[rip]                  /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n	mov	eax, DWORD PTR [rbp-4]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	BYTE PTR [rbp-5], al                                    /* for (i = 1; current_token_text[i] && current_token_text[i] != d; i++) { */\n	jne	.L_emit_token_quote_loop_body\n.L_emit_token_reached_closing_delimiter:\n	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, \"\\\"\"); */\n	mov	rsi, rax\n	mov	edi, 34\n	call	fputc\n	jmp	.L_emit_token_done                                      /* return; */\n.L_emit_token_as_plain_text:\n	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(output_stream, \"%s\", current_token_text); */\n	mov	rdx, QWORD PTR output_stream[rip]\n	mov	rsi, rdx\n	mov	rdi, rax\n	call	fputs\n.L_emit_token_done:\n	leave                                                           /* } */\n	ret\n	.size	emit_token, .-emit_token\n	.section	.rodata\nstr_empty:\n	.string	\"\"\nfmt_indent_and_text:\n	.string	\"%*s%s\"\n	.text\n	.type	emit, @function\n\n/* ---------------------------------------------------------------------- */\n/* void emit(const char *text) */\n/* */\n/* Emit text to output_stream. */\n/* If we are at the start of a line, first output current_indent_columns */\n/* spaces.  After the first character sequence is emitted, clear the */\n/* at_start_of_line flag. */\n/* ---------------------------------------------------------------------- */\nemit:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	QWORD PTR [rbp-8], rdi\n	mov	eax, DWORD PTR at_start_of_line[rip]                    /* fprintf(output_stream, \"%*s%s\", at_start_of_line ? current_indent_columns : 0, \"\", text); */\n	test	eax, eax                                                /* fprintf(output_stream, \"%*s%s\", at_start_of_line ? current_indent_columns : 0, \"\", text); */\n	je	.L_emit_not_at_line_start\n	mov	eax, DWORD PTR current_indent_columns[rip]              /* fprintf(output_stream, \"%*s%s\", at_start_of_line ? current_indent_columns : 0, \"\", text); */\n	jmp	.L_emit_have_indent_amount\n.L_emit_not_at_line_start:\n	mov	eax, 0                                                  /* fprintf(output_stream, \"%*s%s\", at_start_of_line ? current_indent_columns : 0, \"\", text); */\n.L_emit_have_indent_amount:\n	mov	rdi, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, \"%*s%s\", at_start_of_line ? current_indent_columns : 0, \"\", text); */\n	mov	rdx, QWORD PTR [rbp-8]\n	mov	r8, rdx\n	mov	ecx, OFFSET FLAT:str_empty\n	mov	edx, eax\n	mov	esi, OFFSET FLAT:fmt_indent_and_text\n	mov	eax, 0\n	call	fprintf\n	mov	DWORD PTR at_start_of_line[rip], 0                      /* at_start_of_line = 0; */\n	nop                                                             /* } */\n	leave\n	ret\n	.size	emit, .-emit\n	.section	.rodata\nfmt_auto_label_a:\n	.string	\"a%02d \"\n	.text\n	.type	emit_label_a, @function\n\n/* ---------------------------------------------------------------------- */\n/* void emit_label_a(void) */\n/* */\n/* Emit Meta\'s synthetic label \"*1\", formatted here as \"aNN \". */\n/* pending_label_mask controls whether the counter advances on this use. */\n/* ---------------------------------------------------------------------- */\nemit_label_a:\n	push	rbp\n	mov	rbp, rsp\n	mov	eax, DWORD PTR pending_label_mask[rip]                  /* auto_label_a_counter += (pending_label_mask & 1); */\n	and	eax, 1\n	mov	edx, eax\n	mov	eax, DWORD PTR auto_label_a_counter[rip]                /* auto_label_a_counter += (pending_label_mask & 1); */\n	add	eax, edx\n	mov	DWORD PTR auto_label_a_counter[rip], eax\n	mov	edx, DWORD PTR auto_label_a_counter[rip]                /* fprintf(output_stream, \"a%02d \", auto_label_a_counter); */\n	mov	rax, QWORD PTR output_stream[rip]\n	mov	esi, OFFSET FLAT:fmt_auto_label_a\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	eax, DWORD PTR pending_label_mask[rip]                  /* pending_label_mask &= 2; */\n	and	eax, 2\n	mov	DWORD PTR pending_label_mask[rip], eax\n	nop                                                             /* } */\n	pop	rbp\n	ret\n	.size	emit_label_a, .-emit_label_a\n	.section	.rodata\nfmt_auto_label_b:\n	.string	\"b%02d \"\n	.text\n	.type	emit_label_b, @function\n\n/* ---------------------------------------------------------------------- */\n/* void emit_label_b(void) */\n/* */\n/* Emit Meta\'s synthetic label \"*2\", formatted here as \"bNN \". */\n/* pending_label_mask controls whether the counter advances on this use. */\n/* ---------------------------------------------------------------------- */\nemit_label_b:\n	push	rbp\n	mov	rbp, rsp\n	mov	eax, DWORD PTR pending_label_mask[rip]                  /* auto_label_b_counter += (pending_label_mask & 2) >> 1; */\n	sar	eax\n	and	eax, 1\n	mov	edx, eax\n	mov	eax, DWORD PTR auto_label_b_counter[rip]                /* auto_label_b_counter += (pending_label_mask & 2) >> 1; */\n	add	eax, edx\n	mov	DWORD PTR auto_label_b_counter[rip], eax\n	mov	edx, DWORD PTR auto_label_b_counter[rip]                /* fprintf(output_stream, \"b%02d \", auto_label_b_counter); */\n	mov	rax, QWORD PTR output_stream[rip]\n	mov	esi, OFFSET FLAT:fmt_auto_label_b\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	eax, DWORD PTR pending_label_mask[rip]                  /* pending_label_mask &= 1; */\n	and	eax, 1\n	mov	DWORD PTR pending_label_mask[rip], eax\n	nop                                                             /* } */\n	pop	rbp\n	ret\n	.size	emit_label_b, .-emit_label_b\n	.type	emit_newline, @function\n\n/* ---------------------------------------------------------------------- */\n/* void emit_newline(void) */\n/* */\n/* Finish the current output line and reset the label mask so the next */\n/* line may allocate both an A label and a B label again. */\n/* ---------------------------------------------------------------------- */\nemit_newline:\n	push	rbp\n	mov	rbp, rsp\n	mov	DWORD PTR at_start_of_line[rip], 1                      /* at_start_of_line = 1; */\n	mov	DWORD PTR pending_label_mask[rip], 3                    /* pending_label_mask = 3; */\n	mov	rax, QWORD PTR output_stream[rip]                       /* fprintf(output_stream, \"\\n\"); */\n	mov	rsi, rax\n	mov	edi, 10\n	call	fputc\n	nop                                                             /* } */\n	pop	rbp\n	ret\n	.size	emit_newline, .-emit_newline\n	.type	read_literal, @function\n\n/* ---------------------------------------------------------------------- */\n/* void read_literal(const char *literal) */\n/* */\n/* Try to match a fixed literal from the current input position. */\n/* */\n/* On success: */\n/* parse_success_flag = 1 */\n/* current_token_text = matched literal */\n/* */\n/* On failure: */\n/* input_index is restored to its original value */\n/* parse_success_flag = 0 */\n/* ---------------------------------------------------------------------- */\nread_literal:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	QWORD PTR [rbp-24], rdi\n	call	skip_whitespace                                         /* skip_whitespace(); */\n	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */\n	mov	DWORD PTR [rbp-8], eax\n	mov	DWORD PTR [rbp-4], 0                                    /* i = 0; */\n	jmp	.L_read_literal_loop_test                               /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n.L_read_literal_loop_body:\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n	add	DWORD PTR [rbp-4], 1                                    /* i++; */\n.L_read_literal_loop_test:\n	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	je	.L_read_literal_loop_done\n	mov	eax, DWORD PTR [rbp-4]                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	movsx	rdx, eax\n	mov	rax, QWORD PTR [rbp-24]\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	je	.L_read_literal_loop_done\n	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	edx, BYTE PTR [rax]\n	mov	eax, DWORD PTR [rbp-4]                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	movsx	rcx, eax\n	mov	rax, QWORD PTR [rbp-24]\n	add	rax, rcx\n	movzx	eax, BYTE PTR [rax]                                     /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	cmp	dl, al                                                  /* while (input_text[input_index] && l[i] && input_text[input_index] == l[i]) { */\n	je	.L_read_literal_loop_body\n.L_read_literal_loop_done:\n	mov	eax, DWORD PTR [rbp-4]                                  /* if (!l[i]) { */\n	movsx	rdx, eax\n	mov	rax, QWORD PTR [rbp-24]\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* if (!l[i]) { */\n	jne	.L_read_literal_failed\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	mov	eax, DWORD PTR [rbp-8]                                  /* make_token(e); */\n	mov	edi, eax\n	call	make_token\n	jmp	.L_read_literal_done                                    /* } */\n.L_read_literal_failed:\n	mov	eax, DWORD PTR [rbp-8]                                  /* input_index = e; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */\n.L_read_literal_done:\n	nop                                                             /* } */\n	leave\n	ret\n	.size	read_literal, .-read_literal\n	.type	read_id, @function\n\n/* ---------------------------------------------------------------------- */\n/* void read_id(void) */\n/* */\n/* Parse an identifier: */\n/* first char  = alphabetic */\n/* later chars = alphanumeric */\n/* ---------------------------------------------------------------------- */\nread_id:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	call	skip_whitespace                                         /* skip_whitespace(); */\n	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */\n	mov	DWORD PTR [rbp-4], eax\n	call	__ctype_b_loc                                           /* if (isalpha((unsigned char)input_text[input_index])) { */\n	mov	rax, QWORD PTR [rax]                                    /* if (isalpha((unsigned char)input_text[input_index])) { */\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	edx, DWORD PTR input_index[rip]\n	movsx	rdx, edx\n	add	rdx, rcx\n	movzx	edx, BYTE PTR [rdx]\n	movzx	edx, dl\n	add	rdx, rdx\n	add	rax, rdx\n	movzx	eax, WORD PTR [rax]\n	movzx	eax, ax\n	and	eax, 1024\n	test	eax, eax                                                /* if (isalpha((unsigned char)input_text[input_index])) { */\n	je	.L_read_id_first_char_failed\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	jmp	.L_read_id_rest_loop_test                               /* while (isalnum((unsigned char)input_text[input_index])) { */\n.L_read_id_first_char_failed:\n	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */\n	jmp	.L_read_id_done                                         /* return; */\n.L_read_id_rest_loop_body:\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n.L_read_id_rest_loop_test:\n	call	__ctype_b_loc                                           /* while (isalnum((unsigned char)input_text[input_index])) { */\n	mov	rax, QWORD PTR [rax]                                    /* while (isalnum((unsigned char)input_text[input_index])) { */\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	edx, DWORD PTR input_index[rip]\n	movsx	rdx, edx\n	add	rdx, rcx\n	movzx	edx, BYTE PTR [rdx]\n	movzx	edx, dl\n	add	rdx, rdx\n	add	rax, rdx\n	movzx	eax, WORD PTR [rax]\n	movzx	eax, ax\n	and	eax, 8\n	test	eax, eax\n	jne	.L_read_id_rest_loop_body\n	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */\n	mov	edi, eax\n	call	make_token\n.L_read_id_done:\n	leave                                                           /* } */\n	ret\n	.size	read_id, .-read_id\n	.type	read_number, @function\n\n/* ---------------------------------------------------------------------- */\n/* void read_number(void) */\n/* */\n/* Parse an optional leading \'-\' followed by one or more decimal digits. */\n/* ---------------------------------------------------------------------- */\nread_number:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	call	skip_whitespace                                         /* skip_whitespace(); */\n	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */\n	mov	DWORD PTR [rbp-4], eax\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == \'-\') { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 45                                                  /* if (input_text[input_index] == \'-\') { */\n	jne	.L_read_number_check_first_digit\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n.L_read_number_check_first_digit:\n	call	__ctype_b_loc                                           /* if (isdigit((unsigned char)input_text[input_index])) { */\n	mov	rax, QWORD PTR [rax]                                    /* if (isdigit((unsigned char)input_text[input_index])) { */\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	edx, DWORD PTR input_index[rip]\n	movsx	rdx, edx\n	add	rdx, rcx\n	movzx	edx, BYTE PTR [rdx]\n	movzx	edx, dl\n	add	rdx, rdx\n	add	rax, rdx\n	movzx	eax, WORD PTR [rax]\n	movzx	eax, ax\n	and	eax, 2048\n	test	eax, eax                                                /* if (isdigit((unsigned char)input_text[input_index])) { */\n	je	.L_read_number_first_digit_failed\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	jmp	.L_read_number_rest_loop_test                           /* while (isdigit((unsigned char)input_text[input_index])) { */\n.L_read_number_first_digit_failed:\n	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = e; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */\n	jmp	.L_read_number_done                                     /* return; */\n.L_read_number_rest_loop_body:\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n.L_read_number_rest_loop_test:\n	call	__ctype_b_loc                                           /* while (isdigit((unsigned char)input_text[input_index])) { */\n	mov	rax, QWORD PTR [rax]                                    /* while (isdigit((unsigned char)input_text[input_index])) { */\n	mov	rcx, QWORD PTR input_text[rip]\n	mov	edx, DWORD PTR input_index[rip]\n	movsx	rdx, edx\n	add	rdx, rcx\n	movzx	edx, BYTE PTR [rdx]\n	movzx	edx, dl\n	add	rdx, rdx\n	add	rax, rdx\n	movzx	eax, WORD PTR [rax]\n	movzx	eax, ax\n	and	eax, 2048\n	test	eax, eax\n	jne	.L_read_number_rest_loop_body\n	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */\n	mov	edi, eax\n	call	make_token\n.L_read_number_done:\n	leave                                                           /* } */\n	ret\n	.size	read_number, .-read_number\n	.type	read_string, @function\n\n/* ---------------------------------------------------------------------- */\n/* void read_string(void) */\n/* */\n/* Parse a Meta string token delimited by either: */\n/* \'...\' */\n/* tilde...tilde */\n/* */\n/* The whole token, including delimiters, is copied into current_token_text. */\n/* ---------------------------------------------------------------------- */\nread_string:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	call	skip_whitespace                                         /* skip_whitespace(); */\n	mov	eax, DWORD PTR input_index[rip]                         /* e = input_index; */\n	mov	DWORD PTR [rbp-4], eax\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == \'\\\'\' || input_text[input_index] == \'tilde\') { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 39                                                  /* if (input_text[input_index] == \'\\\'\' || input_text[input_index] == \'tilde\') { */\n	je	.L_read_string_has_opening_delimiter\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == \'\\\'\' || input_text[input_index] == \'tilde\') { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 126                                                 /* if (input_text[input_index] == \'\\\'\' || input_text[input_index] == \'tilde\') { */\n	jne	.L_read_string_no_opening_delimiter\n.L_read_string_has_opening_delimiter:\n	mov	rcx, QWORD PTR input_text[rip]                          /* delim = input_text[input_index++]; */\n	mov	eax, DWORD PTR input_index[rip]                         /* delim = input_text[input_index++]; */\n	lea	edx, [rax+1]\n	mov	DWORD PTR input_index[rip], edx\n	cdqe\n	add	rax, rcx                                                /* delim = input_text[input_index++]; */\n	movzx	eax, BYTE PTR [rax]                                     /* delim = input_text[input_index++]; */\n	mov	BYTE PTR [rbp-5], al\n	jmp	.L_read_string_body_loop_test                           /* while (input_text[input_index] && input_text[input_index] != delim) { */\n.L_read_string_body_loop_body:\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == \'\\n\') { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	al, 10                                                  /* if (input_text[input_index] == \'\\n\') { */\n	jne	.L_read_string_not_newline_inside_body\n	mov	eax, DWORD PTR current_input_line[rip]                  /* current_input_line++; */\n	add	eax, 1\n	mov	DWORD PTR current_input_line[rip], eax\n.L_read_string_not_newline_inside_body:\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n.L_read_string_body_loop_test:\n	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && input_text[input_index] != delim) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* while (input_text[input_index] && input_text[input_index] != delim) { */\n	je	.L_read_string_body_loop_done\n	mov	rdx, QWORD PTR input_text[rip]                          /* while (input_text[input_index] && input_text[input_index] != delim) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	BYTE PTR [rbp-5], al                                    /* while (input_text[input_index] && input_text[input_index] != delim) { */\n	jne	.L_read_string_body_loop_body\n.L_read_string_body_loop_done:\n	mov	rdx, QWORD PTR input_text[rip]                          /* if (input_text[input_index] == delim) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	cmp	BYTE PTR [rbp-5], al                                    /* if (input_text[input_index] == delim) { */\n	jne	.L_read_string_maybe_hit_eof\n	mov	eax, DWORD PTR input_index[rip]                         /* input_index++; */\n	add	eax, 1\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	mov	eax, DWORD PTR [rbp-4]                                  /* make_token(e); */\n	mov	edi, eax\n	call	make_token\n	jmp	.L_read_string_done_after_started_string                /* if (input_text[input_index] == delim) { */\n.L_read_string_maybe_hit_eof:\n	mov	rdx, QWORD PTR input_text[rip]                          /* } else if (!input_text[input_index]) { */\n	mov	eax, DWORD PTR input_index[rip]\n	cdqe\n	add	rax, rdx\n	movzx	eax, BYTE PTR [rax]\n	test	al, al                                                  /* } else if (!input_text[input_index]) { */\n	jne	.L_read_string_done_after_started_string\n	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = e; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */\n	jmp	.L_read_string_done_after_started_string                /* if (input_text[input_index] == delim) { */\n.L_read_string_no_opening_delimiter:\n	mov	DWORD PTR parse_success_flag[rip], 0                    /* parse_success_flag = 0; */\n	jmp	.L_read_string_done                                     /* } */\n.L_read_string_done_after_started_string:\n	nop                                                             /* if (input_text[input_index] == delim) { */\n.L_read_string_done:\n	nop                                                             /* } */\n	leave\n	ret\n	.size	read_string, .-read_string\n	.section	.rodata\n	.align 8\nfmt_parse_error:\n	.string	\"Error in current_input_line %i at token \'%s\'\\n\"\n	.text\n	.type	maybe_error, @function\n\n/* ---------------------------------------------------------------------- */\n/* void maybe_error(void) */\n/* */\n/* Meta II semantics: */\n/* - first item in a sequence may fail silently */\n/* - later items are committed, so failure is fatal */\n/* */\n/* This helper implements the fatal case: */\n/* print a diagnostic, delete partial output, free buffers, exit(1). */\n/* ---------------------------------------------------------------------- */\nmaybe_error:\n	push	rbp\n	mov	rbp, rsp\n	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (!parse_success_flag) { */\n	test	eax, eax                                                /* if (!parse_success_flag) { */\n	jne	.L_maybe_error_done_no_error\n	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(stderr, \"Error in current_input_line %i at token \'%s\'\\n\", current_input_line, current_token_text ? current_token_text : \"\"); */\n	test	rax, rax                                                /* fprintf(stderr, \"Error in current_input_line %i at token \'%s\'\\n\", current_input_line, current_token_text ? current_token_text : \"\"); */\n	je	.L_maybe_error_use_empty_token\n	mov	rax, QWORD PTR current_token_text[rip]                  /* fprintf(stderr, \"Error in current_input_line %i at token \'%s\'\\n\", current_input_line, current_token_text ? current_token_text : \"\"); */\n	jmp	.L_maybe_error_have_token_pointer\n.L_maybe_error_use_empty_token:\n	mov	eax, OFFSET FLAT:str_empty                              /* fprintf(stderr, \"Error in current_input_line %i at token \'%s\'\\n\", current_input_line, current_token_text ? current_token_text : \"\"); */\n.L_maybe_error_have_token_pointer:\n	mov	edx, DWORD PTR current_input_line[rip]                  /* fprintf(stderr, \"Error in current_input_line %i at token \'%s\'\\n\", current_input_line, current_token_text ? current_token_text : \"\"); */\n	mov	rdi, QWORD PTR stderr[rip]\n	mov	rcx, rax\n	mov	esi, OFFSET FLAT:fmt_parse_error\n	mov	eax, 0\n	call	fprintf\n	mov	rax, QWORD PTR output_stream[rip]                       /* if (output_stream) { */\n	test	rax, rax                                                /* if (output_stream) { */\n	je	.L_maybe_error_after_optional_output_cleanup\n	mov	rax, QWORD PTR output_stream[rip]                       /* fclose(output_stream); */\n	mov	rdi, rax\n	call	fclose\n	mov	rax, QWORD PTR output_file_name[rip]                    /* remove(output_file_name); */\n	mov	rdi, rax\n	call	remove\n.L_maybe_error_after_optional_output_cleanup:\n	mov	rax, QWORD PTR input_text[rip]                          /* free(input_text); */\n	mov	rdi, rax\n	call	free\n	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */\n	mov	rdi, rax\n	call	free\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_maybe_error_done_no_error:\n	nop                                                             /* } */\n	pop	rbp\n	ret\n	.size	maybe_error, .-maybe_error\n	.type	after_inline_string, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *after_inline_string(const uint64_t *pc) */\n/* */\n/* In the rule table, some opcodes are followed by an inline NUL-terminated */\n/* byte string, padded up to the next 8-byte boundary. */\n/* */\n/* Given pc pointing at the opcode word, return the first 64-bit word */\n/* after that padded string. */\n/* ---------------------------------------------------------------------- */\nafter_inline_string:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	QWORD PTR [rbp-24], rdi\n	mov	rax, QWORD PTR [rbp-24]                                 /* const char *text = (const char *)(pc + 1); */\n	add	rax, 8\n	mov	QWORD PTR [rbp-8], rax\n	mov	rax, QWORD PTR [rbp-8]                                  /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */\n	mov	rdi, rax\n	call	strlen\n	lea	rdx, [rax+1]                                            /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */\n	mov	rax, QWORD PTR [rbp-8]\n	add	rax, rdx\n	mov	QWORD PTR [rbp-16], rax                                 /* uintptr_t q = (uintptr_t)(text + strlen(text) + 1); */\n	mov	rax, QWORD PTR [rbp-16]                                 /* q = (q + 7u) & tilde(uintptr_t)7u; */\n	add	rax, 7\n	and	rax, -8                                                 /* q = (q + 7u) & tilde(uintptr_t)7u; */\n	mov	QWORD PTR [rbp-16], rax\n	mov	rax, QWORD PTR [rbp-16]                                 /* return (const Word *)q; */\n	leave                                                           /* } */\n	ret\n	.size	after_inline_string, .-after_inline_string\n	.section	.rodata\n	.align 8\nfmt_invalid_output_opcode_while_skipping:\n	.string	\"invalid output opcode %llu while skipping\\n\"\n	.text\n	.type	skip_output, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *skip_output(const uint64_t *pc) */\n/* */\n/* Structural scanner used when we want to jump over an output item */\n/* without executing it.  It stops at OP_END_OUTPUT. */\n/* ---------------------------------------------------------------------- */\nskip_output:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	QWORD PTR [rbp-8], rdi\n.L_skip_output_loop:\n	mov	rax, QWORD PTR [rbp-8]                                  /* switch ((int)*pc) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 17                                                 /* switch ((int)*pc) { */\n	je	.L_skip_output_skip_inline_text\n	cmp	eax, 17\n	jg	.L_skip_output_invalid_opcode\n	cmp	eax, 13\n	je	.L_skip_output_found_end_marker\n	cmp	eax, 13\n	jl	.L_skip_output_invalid_opcode\n	sub	eax, 14\n	cmp	eax, 2\n	ja	.L_skip_output_invalid_opcode\n	jmp	.L_skip_output_skip_simple_arg\n.L_skip_output_found_end_marker:\n	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_skip_output_done\n.L_skip_output_skip_simple_arg:\n	add	QWORD PTR [rbp-8], 8                                    /* pc++; */\n	jmp	.L_skip_output_next_item                                /* break; */\n.L_skip_output_skip_inline_text:\n	mov	rax, QWORD PTR [rbp-8]                                  /* pc = after_inline_string(pc); */\n	mov	rdi, rax\n	call	after_inline_string\n	mov	QWORD PTR [rbp-8], rax\n	jmp	.L_skip_output_next_item                                /* break; */\n.L_skip_output_invalid_opcode:\n	mov	rax, QWORD PTR [rbp-8]                                  /* fprintf(stderr, \"invalid output opcode %llu while skipping\\n\", (unsigned long long)*pc); */\n	mov	rdx, QWORD PTR [rax]\n	mov	rax, QWORD PTR stderr[rip]\n	mov	esi, OFFSET FLAT:fmt_invalid_output_opcode_while_skipping\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_skip_output_next_item:\n	jmp	.L_skip_output_loop                                     /* switch ((int)*pc) { */\n.L_skip_output_done:\n	leave                                                           /* } */\n	ret\n	.size	skip_output, .-skip_output\n	.section	.rodata\nmsg_missing_op_end_star:\n	.string	\"missing OP_END_STAR\\n\"\n	.align 8\nfmt_invalid_item_opcode_while_skipping:\n	.string	\"invalid item opcode %llu while skipping\\n\"\n	.text\n	.type	skip_item, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *skip_item(const uint64_t *pc) */\n/* */\n/* Structural scanner for one parse item. */\n/* */\n/* This is the \"find the next instruction\" helper used by: */\n/* - skip_exp2() */\n/* - skip_to_end_exp1() */\n/* - OP_STAR handling */\n/* */\n/* It does not parse input.  It only walks over the encoded rule stream. */\n/* ---------------------------------------------------------------------- */\nskip_item:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	QWORD PTR [rbp-24], rdi\n	mov	rax, QWORD PTR [rbp-24]                                 /* switch ((int)*pc) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 12                                                 /* switch ((int)*pc) { */\n	ja	.L_skip_item_invalid_opcode\n	mov	eax, eax\n	mov	rax, QWORD PTR skip_item_dispatch_table[0+rax*8]\n	jmp	rax\n	.section	.rodata\n	.align 8\n	.align 4\n/* Jump table for skip_item() switch dispatch. */\nskip_item_dispatch_table:\n	.quad	.L_skip_item_invalid_opcode\n	.quad	.L_skip_item_case_call\n	.quad	.L_skip_item_case_read_literal\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_group\n	.quad	.L_skip_item_case_single_word_opcode\n	.quad	.L_skip_item_case_star\n	.quad	.L_skip_item_case_output\n	.quad	.L_skip_item_case_output\n	.text\n.L_skip_item_case_call:\n	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 2; */\n	add	rax, 16\n	jmp	.L_skip_item_done\n.L_skip_item_case_read_literal:\n	mov	rax, QWORD PTR [rbp-24]                                 /* return after_inline_string(pc); */\n	mov	rdi, rax\n	call	after_inline_string\n	jmp	.L_skip_item_done\n.L_skip_item_case_single_word_opcode:\n	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_skip_item_done\n.L_skip_item_case_group:\n	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_to_end_exp1(pc + 1); */\n	add	rax, 8\n	mov	rdi, rax\n	call	skip_to_end_exp1\n	jmp	.L_skip_item_done\n.L_skip_item_case_star:\n	mov	rax, QWORD PTR [rbp-24]                                 /* const Word *next = skip_item(pc + 1); */\n	add	rax, 8\n	mov	rdi, rax\n	call	skip_item\n	mov	QWORD PTR [rbp-8], rax\n	mov	rax, QWORD PTR [rbp-8]                                  /* if ((int)*next != OP_END_STAR) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 18                                                 /* if ((int)*next != OP_END_STAR) { */\n	je	.L_skip_item_star_end_marker_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"missing OP_END_STAR\\n\"); */\n	mov	rcx, rax\n	mov	edx, 20\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_missing_op_end_star\n	call	fwrite\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_skip_item_star_end_marker_ok:\n	mov	rax, QWORD PTR [rbp-8]                                  /* return next + 1; */\n	add	rax, 8\n	jmp	.L_skip_item_done\n.L_skip_item_case_output:\n	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_output(pc + 1); */\n	add	rax, 8\n	mov	rdi, rax\n	call	skip_output\n	jmp	.L_skip_item_done\n.L_skip_item_invalid_opcode:\n	mov	rax, QWORD PTR [rbp-24]                                 /* fprintf(stderr, \"invalid item opcode %llu while skipping\\n\", (unsigned long long)*pc); */\n	mov	rdx, QWORD PTR [rax]\n	mov	rax, QWORD PTR stderr[rip]\n	mov	esi, OFFSET FLAT:fmt_invalid_item_opcode_while_skipping\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_skip_item_done:\n	leave                                                           /* } */\n	ret\n	.size	skip_item, .-skip_item\n	.type	skip_exp2, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *skip_exp2(const uint64_t *pc) */\n/* */\n/* Skip one full sequence until OP_END_EXP2, then return the word after it. */\n/* ---------------------------------------------------------------------- */\nskip_exp2:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	QWORD PTR [rbp-8], rdi\n	jmp	.L_skip_exp2_loop_test                                  /* while ((int)*pc != OP_END_EXP2) { */\n.L_skip_exp2_loop_body:\n	mov	rax, QWORD PTR [rbp-8]                                  /* pc = skip_item(pc); */\n	mov	rdi, rax\n	call	skip_item\n	mov	QWORD PTR [rbp-8], rax\n.L_skip_exp2_loop_test:\n	mov	rax, QWORD PTR [rbp-8]                                  /* while ((int)*pc != OP_END_EXP2) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 19                                                 /* while ((int)*pc != OP_END_EXP2) { */\n	jne	.L_skip_exp2_loop_body\n	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */\n	add	rax, 8\n	leave                                                           /* } */\n	ret\n	.size	skip_exp2, .-skip_exp2\n	.type	skip_to_end_exp1, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *skip_to_end_exp1(const uint64_t *pc) */\n/* */\n/* Skip every alternative in an exp1 block until OP_END_EXP1. */\n/* Used mainly for: */\n/* - skipping a grouped sub-expression structurally */\n/* - skipping remaining alternatives after one alternative matched */\n/* ---------------------------------------------------------------------- */\nskip_to_end_exp1:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	QWORD PTR [rbp-8], rdi\n.L_skip_to_end_exp1_loop:\n	mov	rax, QWORD PTR [rbp-8]                                  /* if ((int)*pc == OP_END_EXP1) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 20                                                 /* if ((int)*pc == OP_END_EXP1) { */\n	jne	.L_skip_to_end_exp1_skip_one_branch\n	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_skip_to_end_exp1_done\n.L_skip_to_end_exp1_skip_one_branch:\n	mov	rax, QWORD PTR [rbp-8]                                  /* pc = skip_exp2(pc); */\n	mov	rdi, rax\n	call	skip_exp2\n	mov	QWORD PTR [rbp-8], rax\n	jmp	.L_skip_to_end_exp1_loop                                /* if ((int)*pc == OP_END_EXP1) { */\n.L_skip_to_end_exp1_done:\n	leave                                                           /* } */\n	ret\n	.size	skip_to_end_exp1, .-skip_to_end_exp1\n	.section	.rodata\nfmt_invalid_output_opcode:\n	.string	\"invalid output opcode %llu\\n\"\n	.text\n	.type	execute_output, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *execute_output(const uint64_t *pc, int newline_after) */\n/* */\n/* Interpret one output item: */\n/* OP_ARG_LABEL_A  -> emit_label_a() */\n/* OP_ARG_LABEL_B  -> emit_label_b() */\n/* OP_ARG_TOKEN    -> emit_token() */\n/* OP_ARG_TEXT     -> emit(inline text) */\n/* */\n/* Stop at OP_END_OUTPUT.  If newline_after is nonzero, emit a final newline. */\n/* ---------------------------------------------------------------------- */\nexecute_output:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 16\n	mov	QWORD PTR [rbp-8], rdi\n	mov	DWORD PTR [rbp-12], esi\n.L_execute_output_loop:\n	mov	rax, QWORD PTR [rbp-8]                                  /* switch ((int)*pc) { */\n	mov	rax, QWORD PTR [rax]\n	sub	eax, 13                                                 /* switch ((int)*pc) { */\n	cmp	eax, 4\n	ja	.L_execute_output_invalid_opcode\n	mov	eax, eax\n	mov	rax, QWORD PTR execute_output_dispatch_table[0+rax*8]\n	jmp	rax\n	.section	.rodata\n	.align 8\n	.align 4\n/* Jump table for execute_output() switch dispatch. */\nexecute_output_dispatch_table:\n	.quad	.L_execute_output_case_end_marker\n	.quad	.L_execute_output_case_label_a\n	.quad	.L_execute_output_case_label_b\n	.quad	.L_execute_output_case_token\n	.quad	.L_execute_output_case_inline_text\n	.text\n.L_execute_output_case_end_marker:\n	cmp	DWORD PTR [rbp-12], 0                                   /* if (newline_after) { */\n	je	.L_execute_output_after_optional_newline\n	call	emit_newline                                            /* emit_newline(); */\n.L_execute_output_after_optional_newline:\n	mov	rax, QWORD PTR [rbp-8]                                  /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_output_done\n.L_execute_output_case_label_a:\n	call	emit_label_a                                            /* emit_label_a(); */\n	add	QWORD PTR [rbp-8], 8                                    /* pc++; */\n	jmp	.L_execute_output_next_item                             /* break; */\n.L_execute_output_case_label_b:\n	call	emit_label_b                                            /* emit_label_b(); */\n	add	QWORD PTR [rbp-8], 8                                    /* pc++; */\n	jmp	.L_execute_output_next_item                             /* break; */\n.L_execute_output_case_token:\n	call	emit_token                                              /* emit_token(); */\n	add	QWORD PTR [rbp-8], 8                                    /* pc++; */\n	jmp	.L_execute_output_next_item                             /* break; */\n.L_execute_output_case_inline_text:\n	mov	rax, QWORD PTR [rbp-8]                                  /* emit((const char *)(pc + 1)); */\n	add	rax, 8\n	mov	rdi, rax                                                /* emit((const char *)(pc + 1)); */\n	call	emit\n	mov	rax, QWORD PTR [rbp-8]                                  /* pc = after_inline_string(pc); */\n	mov	rdi, rax\n	call	after_inline_string\n	mov	QWORD PTR [rbp-8], rax\n	jmp	.L_execute_output_next_item                             /* break; */\n.L_execute_output_invalid_opcode:\n	mov	rax, QWORD PTR [rbp-8]                                  /* fprintf(stderr, \"invalid output opcode %llu\\n\", (unsigned long long)*pc); */\n	mov	rdx, QWORD PTR [rax]\n	mov	rax, QWORD PTR stderr[rip]\n	mov	esi, OFFSET FLAT:fmt_invalid_output_opcode\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_execute_output_next_item:\n	jmp	.L_execute_output_loop                                  /* switch ((int)*pc) { */\n.L_execute_output_done:\n	leave                                                           /* } */\n	ret\n	.size	execute_output, .-execute_output\n	.section	.rodata\nfmt_invalid_parse_opcode:\n	.string	\"invalid parse opcode %llu\\n\"\n	.text\n	.type	execute_parse_item, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *execute_parse_item(const uint64_t *pc) */\n/* */\n/* Execute one parser item and return the address of the next item */\n/* in the current rule table. */\n/* */\n/* Important cases: */\n/* OP_CALL         recurse into another rule\'s exp1 stream */\n/* OP_GROUP        recurse into an inline nested exp1 stream */\n/* OP_STAR         repeatedly execute one item until it fails; */\n/* restore the final failing input position; */\n/* then report success and continue after OP_END_STAR */\n/* ---------------------------------------------------------------------- */\nexecute_parse_item:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 48\n	mov	QWORD PTR [rbp-40], rdi\n	mov	rax, QWORD PTR [rbp-40]                                 /* switch ((int)*pc) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 10                                                 /* switch ((int)*pc) { */\n	ja	.L_execute_parse_item_invalid_opcode\n	mov	eax, eax\n	mov	rax, QWORD PTR execute_parse_item_dispatch_table[0+rax*8]\n	jmp	rax\n	.section	.rodata\n	.align 8\n	.align 4\n/* Jump table for execute_parse_item() switch dispatch. */\nexecute_parse_item_dispatch_table:\n	.quad	.L_execute_parse_item_invalid_opcode\n	.quad	.L_execute_parse_item_case_call\n	.quad	.L_execute_parse_item_case_read_literal\n	.quad	.L_execute_parse_item_case_read_id\n	.quad	.L_execute_parse_item_case_read_number\n	.quad	.L_execute_parse_item_case_read_string\n	.quad	.L_execute_parse_item_case_indent_plus\n	.quad	.L_execute_parse_item_case_indent_minus\n	.quad	.L_execute_parse_item_case_group\n	.quad	.L_execute_parse_item_case_set_flag\n	.quad	.L_execute_parse_item_case_star\n	.text\n.L_execute_parse_item_case_call:\n	mov	rax, QWORD PTR [rbp-40]                                 /* parse_exp1((const Word *)pc[1]); */\n	add	rax, 8\n	mov	rax, QWORD PTR [rax]\n	mov	rdi, rax                                                /* parse_exp1((const Word *)pc[1]); */\n	call	parse_exp1\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 2; */\n	add	rax, 16\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_read_literal:\n	mov	rax, QWORD PTR [rbp-40]                                 /* read_literal((const char *)(pc + 1)); */\n	add	rax, 8\n	mov	rdi, rax                                                /* read_literal((const char *)(pc + 1)); */\n	call	read_literal\n	mov	rax, QWORD PTR [rbp-40]                                 /* return after_inline_string(pc); */\n	mov	rdi, rax\n	call	after_inline_string\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_read_id:\n	call	read_id                                                 /* read_id(); */\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_read_number:\n	call	read_number                                             /* read_number(); */\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_read_string:\n	call	read_string                                             /* read_string(); */\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_indent_plus:\n	mov	eax, DWORD PTR current_indent_columns[rip]              /* current_indent_columns += 2; */\n	add	eax, 2\n	mov	DWORD PTR current_indent_columns[rip], eax\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_indent_minus:\n	mov	eax, DWORD PTR current_indent_columns[rip]              /* current_indent_columns -= 2; */\n	sub	eax, 2\n	mov	DWORD PTR current_indent_columns[rip], eax\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_group:\n	mov	rax, QWORD PTR [rbp-40]                                 /* return parse_exp1(pc + 1); */\n	add	rax, 8\n	mov	rdi, rax\n	call	parse_exp1\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_set_flag:\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	mov	rax, QWORD PTR [rbp-40]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_case_star:\n	mov	rax, QWORD PTR [rbp-40]                                 /* const Word *item_pc = pc + 1; */\n	add	rax, 8\n	mov	QWORD PTR [rbp-8], rax\n	mov	rax, QWORD PTR [rbp-8]                                  /* const Word *after_item = skip_item(item_pc); */\n	mov	rdi, rax\n	call	skip_item\n	mov	QWORD PTR [rbp-16], rax\n	mov	rax, QWORD PTR [rbp-16]                                 /* if ((int)*after_item != OP_END_STAR) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 18                                                 /* if ((int)*after_item != OP_END_STAR) { */\n	je	.L_execute_parse_item_star_loop\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"missing OP_END_STAR\\n\"); */\n	mov	rcx, rax\n	mov	edx, 20\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_missing_op_end_star\n	call	fwrite\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_execute_parse_item_star_loop:\n	mov	eax, DWORD PTR input_index[rip]                         /* save_p = input_index; */\n	mov	DWORD PTR [rbp-20], eax\n	mov	eax, DWORD PTR current_input_line[rip]                  /* save_line = current_input_line; */\n	mov	DWORD PTR [rbp-24], eax\n	mov	rax, QWORD PTR [rbp-8]                                  /* (void)execute_parse_item(item_pc); */\n	mov	rdi, rax\n	call	execute_parse_item\n	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (parse_success_flag) { */\n	test	eax, eax                                                /* if (parse_success_flag) { */\n	jne	.L_execute_parse_item_star_repeat\n	mov	eax, DWORD PTR [rbp-20]                                 /* input_index = save_p; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	eax, DWORD PTR [rbp-24]                                 /* current_input_line = save_line; */\n	mov	DWORD PTR current_input_line[rip], eax\n	nop                                                             /* break; */\n	mov	DWORD PTR parse_success_flag[rip], 1                    /* parse_success_flag = 1; */\n	mov	rax, QWORD PTR [rbp-16]                                 /* return after_item + 1; */\n	add	rax, 8\n	jmp	.L_execute_parse_item_done\n.L_execute_parse_item_star_repeat:\n	nop                                                             /* continue; */\n	jmp	.L_execute_parse_item_star_loop                         /* save_p = input_index; */\n.L_execute_parse_item_invalid_opcode:\n	mov	rax, QWORD PTR [rbp-40]                                 /* fprintf(stderr, \"invalid parse opcode %llu\\n\", (unsigned long long)*pc); */\n	mov	rdx, QWORD PTR [rax]\n	mov	rax, QWORD PTR stderr[rip]\n	mov	esi, OFFSET FLAT:fmt_invalid_parse_opcode\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	mov	edi, 1                                                  /* exit(1); */\n	call	exit\n.L_execute_parse_item_done:\n	leave                                                           /* } */\n	ret\n	.size	execute_parse_item, .-execute_parse_item\n	.type	parse_exp2, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *parse_exp2(const uint64_t *pc) */\n/* */\n/* Parse one sequence. */\n/* */\n/* Meta II rule: */\n/* - if the first parse item fails, the whole sequence fails quietly */\n/* - once the first parse item has succeeded, later parse failures are */\n/* committed errors (handled by maybe_error()) */\n/* */\n/* Output items may appear anywhere in the sequence and are executed */\n/* immediately. */\n/* ---------------------------------------------------------------------- */\nparse_exp2:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	QWORD PTR [rbp-24], rdi\n	mov	DWORD PTR [rbp-4], 1                                    /* int first = 1; */\n	mov	eax, DWORD PTR input_index[rip]                         /* int save_p = input_index; */\n	mov	DWORD PTR [rbp-8], eax\n	mov	eax, DWORD PTR current_input_line[rip]                  /* int save_line = current_input_line; */\n	mov	DWORD PTR [rbp-12], eax\n.L_parse_exp2_loop:\n	mov	rax, QWORD PTR [rbp-24]                                 /* int op = (int)*pc; */\n	mov	rax, QWORD PTR [rax]\n	mov	DWORD PTR [rbp-16], eax                                 /* int op = (int)*pc; */\n	cmp	DWORD PTR [rbp-16], 19                                  /* if (op == OP_END_EXP2) { */\n	jne	.L_parse_exp2_not_end_marker\n	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_parse_exp2_done\n.L_parse_exp2_not_end_marker:\n	cmp	DWORD PTR [rbp-16], 11                                  /* if (op == OP_OUTPUT_NL) { */\n	jne	.L_parse_exp2_not_output_nl\n	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_output(pc + 1, 1); */\n	add	rax, 8\n	mov	esi, 1\n	mov	rdi, rax\n	call	execute_output\n	mov	QWORD PTR [rbp-24], rax\n	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */\n	jmp	.L_parse_exp2_next_item                                 /* continue; */\n.L_parse_exp2_not_output_nl:\n	cmp	DWORD PTR [rbp-16], 12                                  /* if (op == OP_OUTPUT_INLINE) { */\n	jne	.L_parse_exp2_regular_parse_item\n	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_output(pc + 1, 0); */\n	add	rax, 8\n	mov	esi, 0\n	mov	rdi, rax\n	call	execute_output\n	mov	QWORD PTR [rbp-24], rax\n	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */\n	jmp	.L_parse_exp2_next_item                                 /* continue; */\n.L_parse_exp2_regular_parse_item:\n	mov	rax, QWORD PTR [rbp-24]                                 /* pc = execute_parse_item(pc); */\n	mov	rdi, rax\n	call	execute_parse_item\n	mov	QWORD PTR [rbp-24], rax\n	cmp	DWORD PTR [rbp-4], 0                                    /* if (first) { */\n	je	.L_parse_exp2_check_later_item\n	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (!parse_success_flag) { */\n	test	eax, eax                                                /* if (!parse_success_flag) { */\n	jne	.L_parse_exp2_first_item_succeeded\n	mov	eax, DWORD PTR [rbp-8]                                  /* input_index = save_p; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	eax, DWORD PTR [rbp-12]                                 /* current_input_line = save_line; */\n	mov	DWORD PTR current_input_line[rip], eax\n	mov	rax, QWORD PTR [rbp-24]                                 /* return skip_exp2(pc); */\n	mov	rdi, rax\n	call	skip_exp2\n	jmp	.L_parse_exp2_done\n.L_parse_exp2_first_item_succeeded:\n	mov	DWORD PTR [rbp-4], 0                                    /* first = 0; */\n	jmp	.L_parse_exp2_loop\n.L_parse_exp2_check_later_item:\n	call	maybe_error                                             /* maybe_error(); */\n.L_parse_exp2_next_item:\n	jmp	.L_parse_exp2_loop                                      /* for (;;) { */\n.L_parse_exp2_done:\n	leave                                                           /* } */\n	ret\n	.size	parse_exp2, .-parse_exp2\n	.type	parse_exp1, @function\n\n/* ---------------------------------------------------------------------- */\n/* const uint64_t *parse_exp1(const uint64_t *pc) */\n/* */\n/* Parse an alternation: exp2 | exp2 | exp2 ... */\n/* */\n/* For each alternative: */\n/* 1. save input position and line number */\n/* 2. try parse_exp2() */\n/* 3. if it succeeds, skip the remaining alternatives and return */\n/* 4. if it fails, restore saved state and try the next alternative */\n/* ---------------------------------------------------------------------- */\nparse_exp1:\n	push	rbp\n	mov	rbp, rsp\n	sub	rsp, 32\n	mov	QWORD PTR [rbp-24], rdi\n.L_parse_exp1_try_next_alternative:\n	mov	eax, DWORD PTR input_index[rip]                         /* int alt_p = input_index; */\n	mov	DWORD PTR [rbp-4], eax\n	mov	eax, DWORD PTR current_input_line[rip]                  /* int alt_line = current_input_line; */\n	mov	DWORD PTR [rbp-8], eax\n	mov	rax, QWORD PTR [rbp-24]                                 /* pc = parse_exp2(pc); */\n	mov	rdi, rax\n	call	parse_exp2\n	mov	QWORD PTR [rbp-24], rax\n	mov	eax, DWORD PTR parse_success_flag[rip]                  /* if (parse_success_flag) { */\n	test	eax, eax                                                /* if (parse_success_flag) { */\n	je	.L_parse_exp1_alternative_failed\n	jmp	.L_parse_exp1_skip_remaining_alternatives_test          /* while ((int)*pc != OP_END_EXP1) { */\n.L_parse_exp1_skip_remaining_alternatives_body:\n	mov	rax, QWORD PTR [rbp-24]                                 /* pc = skip_exp2(pc); */\n	mov	rdi, rax\n	call	skip_exp2\n	mov	QWORD PTR [rbp-24], rax\n.L_parse_exp1_skip_remaining_alternatives_test:\n	mov	rax, QWORD PTR [rbp-24]                                 /* while ((int)*pc != OP_END_EXP1) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 20                                                 /* while ((int)*pc != OP_END_EXP1) { */\n	jne	.L_parse_exp1_skip_remaining_alternatives_body\n	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */\n	add	rax, 8\n	jmp	.L_parse_exp1_done\n.L_parse_exp1_alternative_failed:\n	mov	eax, DWORD PTR [rbp-4]                                  /* input_index = alt_p; */\n	mov	DWORD PTR input_index[rip], eax\n	mov	eax, DWORD PTR [rbp-8]                                  /* current_input_line = alt_line; */\n	mov	DWORD PTR current_input_line[rip], eax\n	mov	rax, QWORD PTR [rbp-24]                                 /* if ((int)*pc == OP_END_EXP1) { */\n	mov	rax, QWORD PTR [rax]\n	cmp	eax, 20                                                 /* if ((int)*pc == OP_END_EXP1) { */\n	jne	.L_parse_exp1_try_next_alternative\n	mov	rax, QWORD PTR [rbp-24]                                 /* return pc + 1; */\n	add	rax, 8\n.L_parse_exp1_done:\n	leave                                                           /* } */\n	ret\n	.size	parse_exp1, .-parse_exp1\n	.section	.rodata\n	.align 8\nmsg_usage:\n	.string	\"usage: meta2-asm <input> <output>\\n\"\nmode_read_text:\n	.string	\"r\"\nmsg_invalid_input_file:\n	.string	\"invalid input file\\n\"\nmode_write_text:\n	.string	\"w\"\nmsg_invalid_output_file:\n	.string	\"invalid output file\\n\"\nmsg_failed_to_seek_input_file:\n	.string	\"failed to seek input file\\n\"\n	.align 8\nmsg_failed_to_determine_input_size:\n	.string	\"failed to determine input size\\n\"\nmsg_failed_to_rewind_input_file:\n	.string	\"failed to rewind input file\\n\"\n	.align 8\nmsg_out_of_memory_while_reading_input:\n	.string	\"out of memory while reading input\\n\"\nmsg_failed_to_read_input_file:\n	.string	\"failed to read input file\\n\"\n	.align 8\nmsg_out_of_memory_while_preparing_token:\n	.string	\"out of memory while preparing token buffer\\n\"\nfmt_fully_parsed_chars:\n	.string	\"Fully parsed %d characters.\\n\"\nfmt_partial_parse_chars:\n	.string	\"%d/%zu characters processed\\n\"\n	.text\n	.globl	main\n	.type	main, @function\n\n/* ---------------------------------------------------------------------- */\n/* int main(int argc, char **argv) */\n/* */\n/* Driver for the generated compiler: */\n/* 1. open input and output files */\n/* 2. read the whole input file into memory */\n/* 3. initialize an empty token buffer */\n/* 4. interpret the start rule through parse_exp1(main_rule_ptr) */\n/* 5. verify that the whole input was consumed */\n/* ---------------------------------------------------------------------- */\nmain:\n	push	rbp\n	mov	rbp, rsp\n	push	rbx\n	sub	rsp, 40\n	mov	DWORD PTR [rbp-36], edi\n	mov	QWORD PTR [rbp-48], rsi\n	cmp	DWORD PTR [rbp-36], 2                                   /* if (argc < 3) { */\n	jg	.L_main_have_enough_arguments\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"usage: meta2-asm <input> <output>\\n\"); */\n	mov	rcx, rax\n	mov	edx, 34\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_usage\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_have_enough_arguments:\n	mov	rax, QWORD PTR [rbp-48]                                 /* input = fopen(argv[1], \"r\"); */\n	add	rax, 8\n	mov	rax, QWORD PTR [rax]                                    /* input = fopen(argv[1], \"r\"); */\n	mov	esi, OFFSET FLAT:mode_read_text\n	mov	rdi, rax\n	call	fopen\n	mov	QWORD PTR [rbp-24], rax\n	cmp	QWORD PTR [rbp-24], 0                                   /* if (!input) { */\n	jne	.L_main_input_open_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"invalid input file\\n\"); */\n	mov	rcx, rax\n	mov	edx, 19\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_invalid_input_file\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_input_open_ok:\n	mov	rax, QWORD PTR [rbp-48]                                 /* output_file_name = argv[2]; */\n	mov	rax, QWORD PTR [rax+16]\n	mov	QWORD PTR output_file_name[rip], rax\n	mov	rax, QWORD PTR output_file_name[rip]                    /* output_stream = fopen(output_file_name, \"w\"); */\n	mov	esi, OFFSET FLAT:mode_write_text\n	mov	rdi, rax\n	call	fopen\n	mov	QWORD PTR output_stream[rip], rax                       /* output_stream = fopen(output_file_name, \"w\"); */\n	mov	rax, QWORD PTR output_stream[rip]                       /* if (!output_stream) { */\n	test	rax, rax                                                /* if (!output_stream) { */\n	jne	.L_main_output_open_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"invalid output file\\n\"); */\n	mov	rcx, rax\n	mov	edx, 20\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_invalid_output_file\n	call	fwrite\n	mov	rax, QWORD PTR [rbp-24]                                 /* fclose(input); */\n	mov	rdi, rax\n	call	fclose\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_output_open_ok:\n	mov	rax, QWORD PTR [rbp-24]                                 /* if (fseek(input, 0, SEEK_END) != 0) { */\n	mov	edx, 2\n	mov	esi, 0\n	mov	rdi, rax\n	call	fseek\n	test	eax, eax                                                /* if (fseek(input, 0, SEEK_END) != 0) { */\n	je	.L_main_seek_to_end_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"failed to seek input file\\n\"); */\n	mov	rcx, rax\n	mov	edx, 26\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_failed_to_seek_input_file\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_seek_to_end_ok:\n	mov	rax, QWORD PTR [rbp-24]                                 /* length = ftell(input); */\n	mov	rdi, rax\n	call	ftell\n	mov	QWORD PTR [rbp-32], rax\n	cmp	QWORD PTR [rbp-32], 0                                   /* if (length < 0) { */\n	jns	.L_main_have_input_length\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"failed to determine input size\\n\"); */\n	mov	rcx, rax\n	mov	edx, 31\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_failed_to_determine_input_size\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_have_input_length:\n	mov	rax, QWORD PTR [rbp-24]                                 /* if (fseek(input, 0, SEEK_SET) != 0) { */\n	mov	edx, 0\n	mov	esi, 0\n	mov	rdi, rax\n	call	fseek\n	test	eax, eax                                                /* if (fseek(input, 0, SEEK_SET) != 0) { */\n	je	.L_main_rewind_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"failed to rewind input file\\n\"); */\n	mov	rcx, rax\n	mov	edx, 28\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_failed_to_rewind_input_file\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_rewind_ok:\n	mov	rax, QWORD PTR [rbp-32]                                 /* input_text = (char *)malloc((size_t)length + 1); */\n	add	rax, 1                                                  /* input_text = (char *)malloc((size_t)length + 1); */\n	mov	rdi, rax\n	call	malloc\n	mov	QWORD PTR input_text[rip], rax                          /* input_text = (char *)malloc((size_t)length + 1); */\n	mov	rax, QWORD PTR input_text[rip]                          /* if (!input_text) { */\n	test	rax, rax                                                /* if (!input_text) { */\n	jne	.L_main_input_buffer_alloc_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"out of memory while reading input\\n\"); */\n	mov	rcx, rax\n	mov	edx, 34\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_out_of_memory_while_reading_input\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_input_buffer_alloc_ok:\n	mov	rdx, QWORD PTR [rbp-32]                                 /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */\n	mov	rax, QWORD PTR input_text[rip]\n	mov	rcx, QWORD PTR [rbp-24]\n	mov	esi, 1\n	mov	rdi, rax\n	call	fread\n	mov	rdx, rax\n	mov	rax, QWORD PTR [rbp-32]                                 /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */\n	cmp	rdx, rax                                                /* if (fread(input_text, 1, (size_t)length, input) != (size_t)length) { */\n	je	.L_main_input_read_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"failed to read input file\\n\"); */\n	mov	rcx, rax\n	mov	edx, 26\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_failed_to_read_input_file\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_input_read_ok:\n	mov	rdx, QWORD PTR input_text[rip]                          /* input_text[length] = 0; */\n	mov	rax, QWORD PTR [rbp-32]\n	add	rax, rdx\n	mov	BYTE PTR [rax], 0                                       /* input_text[length] = 0; */\n	mov	rax, QWORD PTR [rbp-24]                                 /* fclose(input); */\n	mov	rdi, rax\n	call	fclose\n	mov	edi, 1                                                  /* current_token_text = (char *)malloc(1); */\n	call	malloc\n	mov	QWORD PTR current_token_text[rip], rax                  /* current_token_text = (char *)malloc(1); */\n	mov	rax, QWORD PTR current_token_text[rip]                  /* if (!current_token_text) { */\n	test	rax, rax                                                /* if (!current_token_text) { */\n	jne	.L_main_token_buffer_alloc_ok\n	mov	rax, QWORD PTR stderr[rip]                              /* fprintf(stderr, \"out of memory while preparing token buffer\\n\"); */\n	mov	rcx, rax\n	mov	edx, 43\n	mov	esi, 1\n	mov	edi, OFFSET FLAT:msg_out_of_memory_while_preparing_token\n	call	fwrite\n	mov	eax, 1                                                  /* return 1; */\n	jmp	.L_main_return\n.L_main_token_buffer_alloc_ok:\n	mov	rax, QWORD PTR current_token_text[rip]                  /* current_token_text[0] = 0; */\n	mov	BYTE PTR [rax], 0                                       /* current_token_text[0] = 0; */\n	mov	rax, QWORD PTR main_rule_ptr[rip]                       /* parse_exp1(main_rule_ptr); */\n	mov	rdi, rax\n	call	parse_exp1\n	call	skip_whitespace                                         /* skip_whitespace(); */\n	mov	eax, DWORD PTR input_index[rip]                         /* if ((size_t)input_index == strlen(input_text)) { */\n	movsx	rbx, eax\n	mov	rax, QWORD PTR input_text[rip]                          /* if ((size_t)input_index == strlen(input_text)) { */\n	mov	rdi, rax\n	call	strlen\n	cmp	rbx, rax                                                /* if ((size_t)input_index == strlen(input_text)) { */\n	jne	.L_main_not_fully_parsed\n	mov	edx, DWORD PTR input_index[rip]                         /* fprintf(stdout, \"Fully parsed %d characters.\\n\", input_index); */\n	mov	rax, QWORD PTR stdout[rip]\n	mov	esi, OFFSET FLAT:fmt_fully_parsed_chars\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n	jmp	.L_main_cleanup_and_return_success\n.L_main_not_fully_parsed:\n	mov	rax, QWORD PTR input_text[rip]                          /* fprintf(stderr, \"%d/%zu characters processed\\n\", input_index, strlen(input_text)); */\n	mov	rdi, rax\n	call	strlen\n	mov	rcx, rax\n	mov	edx, DWORD PTR input_index[rip]                         /* fprintf(stderr, \"%d/%zu characters processed\\n\", input_index, strlen(input_text)); */\n	mov	rax, QWORD PTR stderr[rip]\n	mov	esi, OFFSET FLAT:fmt_partial_parse_chars\n	mov	rdi, rax\n	mov	eax, 0\n	call	fprintf\n.L_main_cleanup_and_return_success:\n	mov	rax, QWORD PTR output_stream[rip]                       /* fclose(output_stream); */\n	mov	rdi, rax\n	call	fclose\n	mov	rax, QWORD PTR input_text[rip]                          /* free(input_text); */\n	mov	rdi, rax\n	call	free\n	mov	rax, QWORD PTR current_token_text[rip]                  /* free(current_token_text); */\n	mov	rdi, rax\n	call	free\n	mov	eax, 0                                                  /* return 0; */\n.L_main_return:\n	mov	rbx, QWORD PTR [rbp-8]                                  /* } */\n	leave\n	ret\n	.size	main, .-main\n	.ident	\"GCC: (Debian 14.2.0-19) 14.2.0\"\n	.section	.note.GNU-stack,\"\",@progbits"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_main:
  .quad OP_READ_ID
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz ".section .rodata"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .balign 8"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz ".globl main_rule_ptr"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "main_rule_ptr:"
  .balign 8
  .quad OP_END_OUTPUT
  .quad OP_OUTPUT_NL
  .quad OP_ARG_TEXT
  .asciz "  .quad rule_"
  .balign 8
  .quad OP_ARG_TOKEN
  .quad OP_END_OUTPUT
  .quad OP_END_EXP2
  .quad OP_END_EXP1
  .balign 8
rule_program:
  .quad OP_READ_LITERAL
  .asciz ".syntax"
  .balign 8
  .quad OP_CALL
  .quad rule_declist
  .quad OP_CALL
  .quad rule_support
  .quad OP_CALL
  .quad rule_main
  .quad OP_STAR
  .quad OP_CALL
  .quad rule_stat
  .quad OP_END_STAR
  .quad OP_READ_LITERAL
  .asciz ".end"
  .balign 8
  .quad OP_END_EXP2
  .quad OP_END_EXP1
