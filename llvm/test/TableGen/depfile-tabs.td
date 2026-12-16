// UNSUPPORTED: system-windows
// Use a real tab byte in each path; check the escaped bytes, not display width.
// RUN: rm -rf %t.dir
// RUN: %python -c "import pathlib, subprocess, sys; p=pathlib.Path(sys.argv[1]); p.mkdir(); a=p/('input'+chr(9)+'file.td'); b=p/('included'+chr(9)+'file.td'); o=p/('output'+chr(9)+'file.inc'); d=p/'out.d'; b.write_text('def Included;'+chr(10)); a.write_text('include '+chr(34)+b.name+chr(34)+chr(10)+'def Primary;'+chr(10)); subprocess.run([sys.argv[2], '-print-records', '-I', str(p), str(a), '-o', str(o), '-d', str(d)], check=True); expected=[str(x).encode().replace(bytes([9]), bytes([92,9])) for x in (o,a,b)]; assert d.read_bytes()==expected[0]+b': '+expected[1]+b' '+expected[2]+bytes([10])" "%t.dir" llvm-tblgen

def Placeholder;
