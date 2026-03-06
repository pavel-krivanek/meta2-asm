# meta2-asm - Meta II assembler backend

This repository contains a small self-hosting **Meta II**-style compiler system.
The main source file is **`meta2-asm.txt`**: a grammar plus output actions that generate
**`meta2-asm.S`**, an x86-64 GNU assembler implementation of the compiler itself.

In practice, the repository shows a complete bootstrap chain:

1. start from a small C bootstrap compiler in `bootstrap/`
2. use it to generate the assembler version from `meta2-asm.txt`
3. use the generated `meta2-asm` compiler to build another compiler
4. use that second compiler to compile a sample Mini Pascal program

It is a compact, readable example of a **self-hosting metacompiler**.

## What is in the repository

- `meta2-asm.txt` — the primary source file; a Meta II grammar with embedded output directives
- `meta2-asm.S` — generated assembler source for the Meta II compiler runtime + rule tables
- `mini-pascal-asm.txt` — an example compiler written in the same Meta II-style language
- `mini-pascal-sample.pas` — sample input for the Mini Pascal compiler
- `bootstrap/meta.c` — small C bootstrap compiler
- `bootstrap/readme.txt` — notes on the original bootstrap path
- `Makefile` — end-to-end build of the example pipeline

## Build

The `Makefile` assumes a Unix-like environment with `make` and `cc`.
The generated assembler uses **GNU assembler syntax** in Intel mode and targets
**System V AMD64**.

```bash
make
```

That build does the following:

- compiles `meta2-asm.S` into the `meta2-asm` executable
- uses `meta2-asm` to translate `mini-pascal-asm.txt` into `mini-pascal-asm.S`
- compiles `mini-pascal-asm.S` into the `mini-pascal-asm` executable
- uses `mini-pascal-asm` to translate `mini-pascal-sample.pas` into `mini-pascal-sample.S`
- compiles `mini-pascal-sample.S` into the final sample program

Run the generated sample:

```bash
./mini-pascal-sample
```

Expected output:

```text
120
23
11
223
```

## Using the compiler directly

The generated compiler follows this shape:

```bash
./meta2-asm <input-grammar.txt> <output-file.S>
```

Example:

```bash
./meta2-asm mini-pascal-asm.txt mini-pascal-asm.S
```

Then compile the generated assembler file with your C compiler driver:

```bash
cc -no-pie -O2 mini-pascal-asm.S -o mini-pascal-asm
```

## How `meta2-asm.txt` is structured

`meta2-asm.txt` is the heart of the project. It defines the grammar of the Meta II-like
source language and the output instructions used to emit the target assembler.

At a high level:

- `.syntax [ ... ] program` declares the named rules and the entry point
- rules such as `program`, `exp1`, `exp2`, `exp3`, `output`, and `arg` define the language
- built-ins such as `.id`, `.number`, and `.string` recognize common token kinds
- `|` introduces alternatives
- `$` means repetition
- parentheses group sub-expressions
- `{ ... }` emits output followed by a newline
- `< ... >` emits output inline
- `*` refers to the most recently matched token
- `*1` and `*2` emit generated labels

The large `support` section at the end emits the runtime support code in assembler.
That runtime interprets the rule tables generated from the grammar rules above it.

## Why this repository is interesting

This is more than a parser example:

- it demonstrates a **Meta II-style compiler description language**
- it emits a working compiler in **GNU x86-64 assembly**
- it is effectively **self-hosting**
- it includes a nontrivial follow-on example: a tiny **Mini Pascal to assembly** compiler

Because the implementation is small and file-based, it is useful for studying:

- recursive-descent style parsing
- syntax-directed translation
- bootstrapping and self-hosting compilers
- how grammars can directly drive code emission

## Bootstrap notes

The `bootstrap/` directory documents the initial path used to obtain `meta2-asm.S`.
In short:

1. compile `bootstrap/meta.c`
2. use it to translate `bootstrap/meta2-asm.txt`
3. compile the generated C output
4. use that generated compiler to produce `meta2-asm.S`

Those steps are recorded in `bootstrap/readme.txt`.

## Meta II background

**Meta II** was one of the early compiler-writing systems. Instead of writing a compiler
entirely by hand, you describe a language using syntax equations and attach output actions.
The Meta compiler then translates that description into another compiler or translator.

A few points that are helpful when reading this repository:

- Meta II descriptions look a bit like BNF, but they are operational: rule order matters
- the language mixes parsing logic with output directives
- self-hosting is a central idea: a compiler can be described in its own metalanguage
- many later parser generators and compiler-compilers can be understood in light of this lineage

This repository is not a literal historical reconstruction of the 1964 system. It is a modern,
practical implementation in the same tradition, with an assembler backend and a small example language.

## Suggested reading order

If you are new to the codebase, this order works well:

1. `Makefile`
2. `meta2-asm.txt`
3. `mini-pascal-asm.txt`
4. `mini-pascal-sample.pas`
5. generated `meta2-asm.S` only after the grammar makes sense

That sequence makes the project much easier to understand than starting with the assembler output.

## How this implementation differs from the original Meta II

This project is best read as a **modern Meta II-inspired implementation**, not as a literal reconstruction of Schorre’s 1963–1964 system.

- **Different target and runtime model.**
  The original Meta II was designed for the IBM 1401 era and generated code for the Meta II machine, an interpretive virtual machine rather than native host assembly. In this repository, `meta2-asm.txt` generates **GNU x86-64 assembler** (`meta2-asm.S`) for a modern Unix-like toolchain, and the result is compiled into a normal native executable.

- **Modernized surface syntax.**
  Original Meta II notation used `/` for alternation and ended equations with `.,` because of keypunch-era character limitations. It also used forms such as `.OUT(...)` and `.EMPTY` in published examples. This implementation uses a cleaner modern syntax: `|` for alternation, normal `;` terminators, a top-level `.syntax ... .end` wrapper, and output forms written as `{ ... }` and `< ... >`.

- **A different internal compiler architecture.**
  In Schorre’s description, each syntax equation is translated into a recursive subroutine. Here, the grammar is compiled into opcode tables (`.quad OP_*` sequences), and a shared assembler runtime interprets those tables. So the project keeps the Meta II flavor, but the implementation strategy is more explicitly table-driven than the original presentation.

- **Repository-specific extensions for code generation.**
  This version adds conveniences that are tailored to emitting readable assembler, including explicit output modes for newline vs inline emission, synthetic labels `*1` and `*2`, and indentation controls such as `.lm+` and `.lm-`. These are practical additions for this backend rather than attempts to preserve the historical surface exactly.

- **A different bootstrap story.**
  The original Meta II grew out of META I and was presented as a self-hosting metacompiler that could reproduce its own compiler description. This repository instead uses a small C bootstrap (`bootstrap/meta.c`) and then moves into the assembler-based self-hosting pipeline centered on `meta2-asm.txt`.

- **Designed for readability on current systems.**
  The historical system was constrained by very small machines, limited character sets, and an interpreter-oriented target. This repository keeps the core idea — a grammar mixed with output actions that can describe a compiler in its own metalanguage — but reshapes it for a current reader, current assemblers, and a simple `make`-driven workflow.

In other words, the important continuity is **the metacompiler idea**; the main differences are the **syntax cleanup, native x86-64 assembler backend, and modern bootstrap/runtime engineering**.

## Further reading

- [D. Val Schorre, *META II: A Syntax-Oriented Compiler Writing Language* (ACM, 1964)](https://dl.acm.org/doi/10.1145/800257.808896)
- [META II overview on Wikipedia](https://en.wikipedia.org/wiki/META_II)
- [Metacompilation overview](https://en.wikipedia.org/wiki/Metacompilation)
- [siraben/meta-yacc](https://github.com/siraben/meta-yacc) — the bootstrap notes in `bootstrap/readme.txt` point to this repository as the origin of the bootstrap path
- IBM 1401 archive mirror of the original paper: <https://ibm-1401.info/Meta-II-schorre.pdf>
- Historical notes and related material: <https://en.wikipedia.org/wiki/META_II>
