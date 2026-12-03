# my-cat-x86_64

A 64-bit x86_64 Linux `cat` utility written in assembly (`my_cat.s`) using raw Linux system calls.

## Features
- Reads one or more files in order, or falls back to `stdin` when no files are given
- Supports `-n` line numbering
- Logs open errors to `stderr`

## Build & Test
```bash
make
make test
