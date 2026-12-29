// Make a real primary, included and output file with Make-special characters.
// TableGen must emit the same escaping as Clang's Make-style depfiles.
// RUN: rm -rf %t.dir
// RUN: %python -c "import pathlib, subprocess, sys; p=pathlib.Path(sys.argv[1]); p.mkdir(); special=chr(35)+chr(36); a=p/('input'+special+'.td'); b=p/('included'+special+'.td'); o=p/('output'+special+'.inc'); d=p/'out.d'; b.write_text('def Included;'+chr(10)); a.write_text('include '+chr(34)+b.name+chr(34)+chr(10)+'def Primary;'+chr(10)); subprocess.run([sys.argv[2], '-print-records', '-I', str(p), str(a), '-o', str(o), '-d', str(d)], check=True); expected=[str(x).encode().replace(bytes([35]), bytes([92,35])).replace(bytes([36]), bytes([36,36])).replace(bytes([32]), bytes([92,32])) for x in (o,a,b)]; assert d.read_bytes()==expected[0]+b': '+expected[1]+b' '+expected[2]+bytes([10])" "%t.dir" llvm-tblgen
// UNSUPPORTED: system-windows

def Placeholder;
