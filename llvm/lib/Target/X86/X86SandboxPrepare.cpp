//===-- X86SandboxPrepare.cpp - Sandbox call preparation ------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Intrinsic legalization and address lowering can create indirect calls after
// NativeSandboxPass has run. Prepare the selected transfers before register
// allocation, so X86SandboxPass can retain its reaching-definition verification
// and emit the checks after physical registers and stack frames are finalized.
//
//===----------------------------------------------------------------------===//

#include "X86.h"
#include "X86InstrInfo.h"
#include "X86Subtarget.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/CodeGen/MachineFunction.h"
#include "llvm/CodeGen/MachineFunctionPass.h"
#include "llvm/CodeGen/MachineInstrBuilder.h"
#include "llvm/CodeGen/MachineRegisterInfo.h"
#include "llvm/IR/Function.h"
#include "llvm/IR/Module.h"
#include "llvm/Support/ErrorHandling.h"

// Shared with the late sandbox emitter and the integrated assembler.
bool isSandboxSWCFI();

using namespace llvm;

#define DEBUG_TYPE "x86-sandbox-prepare"

class X86SandboxPrepare : public MachineFunctionPass {
public:
  static char ID;

  X86SandboxPrepare() : MachineFunctionPass(ID) {
    initializeX86SandboxPreparePass(*PassRegistry::getPassRegistry());
  }

  StringRef getPassName() const override {
    return "X86 Sandbox Control Transfer Preparation";
  }

  void getAnalysisUsage(AnalysisUsage &AU) const override {
    AU.setPreservesCFG();
    MachineFunctionPass::getAnalysisUsage(AU);
  }

  bool runOnMachineFunction(MachineFunction &MF) override;
};

char X86SandboxPrepare::ID = 0;

INITIALIZE_PASS(X86SandboxPrepare, DEBUG_TYPE,
                "X86 Sandbox Control Transfer Preparation", false, false)

static bool isMemoryIndirectJump(const MachineInstr &MI) {
  switch (MI.getOpcode()) {
  case X86::CALL64m:
  case X86::TCRETURNmi64:
  case X86::JMP64m:
    return true;
  default:
    return false;
  }
}

bool X86SandboxPrepare::runOnMachineFunction(MachineFunction &MF) {
  Function &F = MF.getFunction();
  if (!F.getParent()->getModuleFlag("SandboxModeSWCFI") && !isSandboxSWCFI())
    return false;

  const X86Subtarget &ST = MF.getSubtarget<X86Subtarget>();
  if (!ST.is64Bit())
    report_fatal_error("GraalOS SWCFI preparation requires x86-64");

  const X86InstrInfo &TII = *ST.getInstrInfo();
  const X86RegisterInfo &TRI = *ST.getRegisterInfo();
  MachineRegisterInfo &MRI = MF.getRegInfo();
  bool Changed = false;

  // Stack-probe calls are inserted after this pass, during frame lowering.
  // Their producer adds the preparation pseudo; set the frame requirement now.
  if (ST.getTargetLowering()->hasStackProbeSymbol(MF) &&
      !F.hasFnAttribute("has-cfi")) {
    F.addFnAttr("has-cfi", "true");
    Changed = true;
  }

  for (MachineBasicBlock &MBB : MF) {
    for (MachineInstr &Original : make_early_inc_range(MBB)) {
      if (!Original.isCall() && !Original.isIndirectBranch())
        continue;

      MachineInstr *MI = &Original;
      if (isMemoryIndirectJump(*MI)) {
        // Keep the load separate: checking one loaded address and then calling
        // through memory again could use a different target.
        Register Loaded = MRI.createVirtualRegister(&X86::GR64RegClass);
        SmallVector<MachineInstr *, 2> Unfolded;
        if (!TII.unfoldMemoryOperand(MF, *MI, Loaded, true, false, Unfolded))
          report_fatal_error("Cannot unfold GraalOS indirect control transfer");
        for (MachineInstr *NewMI : Unfolded) {
          NewMI->setDebugLoc(MI->getDebugLoc());
          MBB.insert(MI->getIterator(), NewMI);
        }
        MachineInstr *Transfer = Unfolded.back();
        Transfer->setFlags(MI->getFlags());
        // Replacing the five address operands with one register shifts the
        // implicit result operands. Preserve instruction-reference debug info
        // using substitutions rather than reusing the old instruction number.
        if (unsigned OldNum = MI->peekDebugInstrNum()) {
          for (unsigned I = 0; I < MI->getNumOperands(); ++I) {
            const MachineOperand &MO = MI->getOperand(I);
            if (!MO.isReg() || !MO.isDef())
              continue;
            int NewIdx =
                Transfer->findRegisterDefOperandIdx(MO.getReg(), nullptr);
            if (NewIdx >= 0)
              MF.makeDebugValueSubstitution({OldNum, I},
                                            {Transfer->getDebugInstrNum(),
                                             static_cast<unsigned>(NewIdx)});
          }
        }
        // This also copies heap allocation, PC section, and MMRA metadata.
        Transfer->cloneInstrSymbols(MF, *MI);
        Transfer->setCFIType(MF, MI->getCFIType());
        if (MI->shouldUpdateAdditionalCallInfo())
          MF.moveAdditionalCallInfo(MI, Transfer);
        MI->eraseFromParent();
        MI = Transfer;
        Changed = true;
      }

      MachineOperand &Target = MI->getOperand(0);
      if (!Target.isReg())
        continue; // Direct calls retain their existing, cheaper handling.

      // The late check can push a register. Disable red-zone allocation before
      // frame layout, including for indirect tail calls in otherwise leaf code.
      if (!F.hasFnAttribute("has-cfi")) {
        F.addFnAttr("has-cfi", "true");
        Changed = true;
      }

      if (Target.getReg().isVirtual()) {
        MachineInstr *Def = MRI.getUniqueVRegDef(Target.getReg());
        if (Def && Def->getOpcode() == X86::X86_sandboxcfi)
          continue;
      }

      const TargetRegisterClass *RC = MI->getRegClassConstraint(0, &TII, &TRI);
      if (!RC)
        report_fatal_error("Missing GraalOS control-transfer register class");
      Register Prepared = MRI.createVirtualRegister(RC);
      BuildMI(MBB, MI->getIterator(), MI->getDebugLoc(),
              TII.get(X86::X86_sandboxcfi), Prepared)
          .addReg(Target.getReg(), getUndefRegState(Target.isUndef()));
      Target.setReg(Prepared);
      Target.setIsKill(false);
      Changed = true;
    }
  }
  return Changed;
}

FunctionPass *llvm::createX86SandboxPreparePass() {
  return new X86SandboxPrepare();
}
