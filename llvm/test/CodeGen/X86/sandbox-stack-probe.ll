; RUN: llc -code-model=large -relocation-model=static -O0 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -code-model=large -relocation-model=static -O2 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -code-model=large -relocation-model=pic -O2 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -code-model=small -relocation-model=pic -O2 < %s | FileCheck %s --check-prefix=SMALL
;
; Stack probes are emitted during frame lowering, after register allocation.
; Their physical-register target must also pass through the preparation pseudo.
; LARGE-LABEL: stack_probe:
; LARGE: movabsq $test_stack_probe, %r11
; LARGE: pushq %r12
; LARGE: addl $98693133,
; LARGE: popq %r12
; LARGE: jne
; LARGE: callq *%r11
; LARGE-NEXT: endbr64
; SMALL-LABEL: stack_probe:
; SMALL-NOT: addl
; SMALL: callq test_stack_probe

target triple = "x86_64-unknown-linux-musl_swcfi"
!llvm.module.flags = !{!0, !1}
!0 = !{i32 1, !"SandboxModeSWCFI", i32 1}
!1 = !{i32 8, !"cf-protection-branch", i32 1}
declare void @consume(ptr)
define void @stack_probe() #0 {
  %buffer = alloca [8192 x i8], align 16
  call void @consume(ptr %buffer)
  ret void
}
attributes #0 = { "probe-stack"="test_stack_probe" "stack-probe-size"="4096" }
