// Verify that the output, primary input and included input are each escaped
// in the Make-style depfile when their names contain spaces.
// RUN: split-file %s "%t.space dir"
// RUN: llvm-tblgen -print-records -I "%t.space dir" "%t.space dir/input file.td" -o "%t.space dir/output file.inc" -d "%t.space dir/output.d"
// RUN: FileCheck %s --input-file="%t.space dir/output.d"

// CHECK: {{.*}}space\ dir{{[/\\]}}output\ file.inc: {{.*}}space\ dir{{[/\\]}}input\ file.td {{.*}}space\ dir{{[/\\]}}included\ file.td

//--- input file.td
include "included file.td"
def Primary;

//--- included file.td
def Included;
