// RUN: %clangxx -### -S -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-stop-after=4294967295 -ftrivial-auto-var-init-max-size=4294967295 %s 2>&1 | FileCheck %s --check-prefix=VALID
// RUN: %clangxx -fsyntax-only -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-stop-after=0x10 -ftrivial-auto-var-init-max-size=010 %s
// RUN: not %clangxx -### -S -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-stop-after=4294967296 %s 2>&1 | FileCheck %s --check-prefix=STOP --implicit-check-not='PLEASE submit a bug report'
// RUN: not %clangxx -### -S -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-max-size=4294967296 %s 2>&1 | FileCheck %s --check-prefix=SIZE --implicit-check-not='PLEASE submit a bug report'
// RUN: not %clangxx -### -S -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-stop-after=1suffix %s 2>&1 | FileCheck %s --check-prefix=STOP
// RUN: not %clangxx -### -S -ftrivial-auto-var-init=zero -ftrivial-auto-var-init-max-size=1suffix %s 2>&1 | FileCheck %s --check-prefix=SIZE

// VALID-DAG: "-ftrivial-auto-var-init-stop-after=4294967295"
// VALID-DAG: "-ftrivial-auto-var-init-max-size=4294967295"
// STOP: error: '-ftrivial-auto-var-init-stop-after=*' only accepts positive integers up to 4294967295
// SIZE: error: '-ftrivial-auto-var-init-max-size=*' only accepts positive integers (in bytes) up to 4294967295
