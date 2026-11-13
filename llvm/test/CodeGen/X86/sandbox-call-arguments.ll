; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=static -O0 < %s | FileCheck %s --check-prefixes=COMMON,LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=static -O2 < %s | FileCheck %s --check-prefixes=COMMON,LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=large -relocation-model=pic -O2 < %s | FileCheck %s --check-prefixes=COMMON,LARGE
; RUN: llc -mtriple=x86_64-unknown-linux-musl_swcfi -code-model=small -relocation-model=pic -O2 < %s | FileCheck %s --check-prefixes=COMMON,SMALL
;
; preserve_nonecc passes the eleventh integer argument in R11/R11D. The late
; SWCFI check must restore it before the call. Named calls become indirect in
; the large code model; function-pointer calls require preservation in both.

!llvm.module.flags = !{!0, !1}
!0 = !{i32 1, !"SandboxModeSWCFI", i32 1}
!1 = !{i32 8, !"cf-protection-branch", i32 1}

declare preserve_nonecc void @callee64(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)
declare preserve_nonecc void @callee32(i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32)
declare ptr @llvm.sandboxcfi.p0.p0(ptr)

; LARGE-LABEL: named_i64:
; LARGE: pushq %r11
; LARGE-NEXT: movq [[TARGET64:%[a-z0-9]+]], %r11
; LARGE-NEXT: movl (%r11), %r11
; LARGE-NEXT: addl $98693133, %r11
; LARGE-NEXT: popq %r11
; LARGE-NEXT: jne
; LARGE-NEXT: callq *[[TARGET64]]
; LARGE-NEXT: endbr64
; SMALL-LABEL: named_i64:
; SMALL-NOT: pushq %r11
; SMALL: callq callee64

define void @named_i64() #0 {
  call preserve_nonecc void @callee64(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11)
  ret void
}

; LARGE-LABEL: named_i32:
; LARGE: pushq %r11
; LARGE-NEXT: movq [[TARGET32:%[a-z0-9]+]], %r11
; LARGE-NEXT: movl (%r11), %r11
; LARGE-NEXT: addl $98693133, %r11
; LARGE-NEXT: popq %r11
; LARGE-NEXT: jne
; LARGE-NEXT: callq *[[TARGET32]]
; LARGE-NEXT: endbr64
; SMALL-LABEL: named_i32:
; SMALL-NOT: pushq %r11
; SMALL: callq callee32

define void @named_i32() #0 {
  call preserve_nonecc void @callee32(i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11)
  ret void
}

; COMMON-LABEL: indirect_i64:
; COMMON: pushq %r11
; COMMON-NEXT: movq [[TARGET64:%[a-z0-9]+]], %r11
; COMMON-NEXT: movl (%r11), %r11
; COMMON-NEXT: addl $98693133, %r11
; COMMON-NEXT: popq %r11
; COMMON-NEXT: jne
; COMMON-NEXT: callq *[[TARGET64]]
; COMMON-NEXT: endbr64

define void @indirect_i64(ptr %function) #0 {
  %prepared = call ptr @llvm.sandboxcfi.p0.p0(ptr %function)
  call preserve_nonecc void %prepared(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11)
  ret void
}

; COMMON-LABEL: indirect_i32:
; COMMON: pushq %r11
; COMMON-NEXT: movq [[TARGET32:%[a-z0-9]+]], %r11
; COMMON-NEXT: movl (%r11), %r11
; COMMON-NEXT: addl $98693133, %r11
; COMMON-NEXT: popq %r11
; COMMON-NEXT: jne
; COMMON-NEXT: callq *[[TARGET32]]
; COMMON-NEXT: endbr64

define void @indirect_i32(ptr %function) #0 {
  %prepared = call ptr @llvm.sandboxcfi.p0.p0(ptr %function)
  call preserve_nonecc void %prepared(i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11)
  ret void
}

; Ordinary SysV calls retain the cheaper scratch-register handling.
; COMMON-LABEL: sysv_indirect:
; COMMON-NOT: pushq %r11
; COMMON: callq *

define void @sysv_indirect(ptr %function) #0 {
  %prepared = call ptr @llvm.sandboxcfi.p0.p0(ptr %function)
  call void %prepared(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6)
  ret void
}

attributes #0 = { "disable-tail-calls"="true" }
