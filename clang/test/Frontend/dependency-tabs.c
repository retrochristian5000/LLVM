// UNSUPPORTED: system-windows
// RUN: rm -rf %t.dir
// RUN: mkdir -p %t.dir
// RUN: %python -c "import pathlib,sys; p=pathlib.Path(sys.argv[1]); h='a'+chr(9)+'b.h'; (p/h).write_text(''); (p/'input.c').write_text('#include '+chr(34)+h+chr(34)+chr(10))" "%t.dir"
// RUN: cd %t.dir
// RUN: %clang -MM -MF out.d input.c
// RUN: %python -c "import pathlib; assert b'a'+bytes([92,9])+b'b.h' in pathlib.Path('out.d').read_bytes()"
