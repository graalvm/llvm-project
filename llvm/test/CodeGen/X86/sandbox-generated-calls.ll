; NOTE: Runtime helper calls are created after NativeSandboxPass. The machine
; preparation pass must protect them without relying on an IR CallBase.
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=static -O0 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=static -O2 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=pic -O2 < %s | FileCheck %s --check-prefix=LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=small -relocation-model=pic -O2 < %s | FileCheck %s --check-prefix=SMALL

!llvm.module.flags = !{!0, !1}
!0 = !{i32 1, !"SandboxModeSWCFI", i32 1}
!1 = !{i32 8, !"cf-protection-branch", i32 1}

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare double @llvm.sin.f64(double)
declare i64 @external_target(i64)
declare ptr @llvm.sandboxcfi.p0.p0(ptr)

; LARGE-LABEL: memset_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: memset_call:
; SMALL-NOT: addl
; SMALL: callq memset

define void @memset_call(ptr %destination, i64 %length) {
  call void @llvm.memset.p0.i64(ptr %destination, i8 0, i64 %length, i1 false)
  ret void
}

; LARGE-LABEL: memcpy_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: memcpy_call:
; SMALL-NOT: addl
; SMALL: callq memcpy

define void @memcpy_call(ptr %destination, ptr %source, i64 %length) {
  call void @llvm.memcpy.p0.p0.i64(ptr %destination, ptr %source, i64 %length, i1 false)
  ret void
}

; LARGE-LABEL: memmove_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: memmove_call:
; SMALL-NOT: addl
; SMALL: callq memmove

define void @memmove_call(ptr %destination, ptr %source, i64 %length) {
  call void @llvm.memmove.p0.p0.i64(ptr %destination, ptr %source, i64 %length, i1 false)
  ret void
}

; Arithmetic legalization can create compiler-rt calls without any IR intrinsic.
; LARGE-LABEL: divide_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: divide_call:
; SMALL-NOT: addl
; SMALL: callq __divti3

define i128 @divide_call(i128 %dividend, i128 %divisor) {
  %result = sdiv i128 %dividend, %divisor
  ret i128 %result
}

; LARGE-LABEL: sin_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: sin_call:
; SMALL-NOT: addl
; SMALL: callq sin

define double @sin_call(double %value) #0 {
  %result = call double @llvm.sin.f64(double %value)
  ret double %result
}

; A named IR call can also become indirect in the large code model.
; LARGE-LABEL: named_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: named_call:
; SMALL-NOT: addl
; SMALL: callq external_target

define i64 @named_call(i64 %value) {
  %result = call i64 @external_target(i64 %value)
  ret i64 %result
}

; LARGE-LABEL: named_tail_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE: jmpq *
; SMALL-LABEL: named_tail_call:
; SMALL-NOT: addl
; SMALL: jmp external_target

define i64 @named_tail_call(i64 %value) {
  %result = tail call i64 @external_target(i64 %value)
  ret i64 %result
}

; Existing IR preparation must not cause a second runtime check.
; LARGE-LABEL: prepared_call:
; LARGE: addl $98693133,
; LARGE: jne
; LARGE-NOT: addl
; LARGE: callq *
; LARGE-NEXT: endbr64
; SMALL-LABEL: prepared_call:
; SMALL: addl $98693133,
; SMALL: jne
; SMALL-NOT: addl
; SMALL: callq *

define i64 @prepared_call(ptr %function, i64 %value) {
  %prepared = call ptr @llvm.sandboxcfi.p0.p0(ptr %function)
  %result = call i64 %prepared(i64 %value)
  ret i64 %result
}

attributes #0 = { "disable-tail-calls"="true" }
