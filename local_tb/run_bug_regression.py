#!/usr/bin/env python3
"""
Mutation / Bug-Injection Regression Runner for apb_spi_master.
Compiles and executes the Clean DUT plus all 10 injected silicon bugs
(BUG_1 .. BUG_10) using Verilator 5.x (--binary --timing --assert).
"""

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD_BASE = Path("/tmp/apb_spi_build/bug_reg")

RTL_FILES = [
    "rtl/apb_spi_pkg.sv",
    "rtl/sync_fifo.sv",
    "rtl/spi_shift_engine.sv",
    "rtl/apb_spi_master.sv",
    "sva/apb_spi_sva.sv",
    "local_tb/spi_slave_bfm.sv",
    "local_tb/tb_apb_spi_local.sv",
]

BUG_CATALOG = {
    "CLEAN":  "Golden Clean RTL (no injected faults)",
    "BUG_1":  "Off-by-one TX FIFO full (tx_count >= FIFO_DEPTH - 1)",
    "BUG_2":  "APB3 PSLVERR asserted prematurely during SETUP phase",
    "BUG_3":  "W1C fails to clear INT_STAT[5] (XFER_DONE_IS)",
    "BUG_4":  "Wrong SPI sampling edge in CPHA==1 (samples leading edge)",
    "BUG_5":  "Reset value mismatch on CLK_DIV (0x0005 instead of 0x0002)",
    "BUG_6":  "Premature cs_n deassertion during final bit shift",
    "BUG_7":  "LSB-first RX bit-order reversal (shifts MSB-first)",
    "BUG_8":  "RX FIFO overflow fails to set INT_STAT[3] (RX_OVF_IS)",
    "BUG_9":  "Interrupt mask bypass (irq = |int_stat ignoring INT_EN)",
    "BUG_10": "Unmapped APB address (> 0x24) fails to assert PSLVERR",
}


def run_case(case_name: str, extra_define: str = "") -> dict:
    mdir = BUILD_BASE / case_name.lower()
    shutil.rmtree(mdir, ignore_errors=True)
    mdir.mkdir(parents=True, exist_ok=True)

    try:
        cmd = [
            "verilator",
            "--binary",
            "--timing",
            "--assert",
            "--build-jobs",
            "0",
            "-Wall",
            "-Wno-DECLFILENAME",
            "-Wno-TIMESCALEMOD",
            "-Wno-SYNCASYNCNET",
            "-Wno-UNUSEDSIGNAL",
            "-Wno-UNUSEDPARAM",
            "-Wno-BLKSEQ",
            "-Irtl",
            "--Mdir",
            str(mdir),
            "--top-module",
            "tb_apb_spi_local",
        ]
        if extra_define:
            cmd.append(extra_define)
        cmd.extend(RTL_FILES)

        comp = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
        if comp.returncode != 0:
            return {
                "case": case_name,
                "compiled": False,
                "passed": False,
                "signature": f"COMPILE_ERROR: {comp.stderr.strip()[:180]}",
                "stdout": comp.stdout + comp.stderr,
            }

        sim_bin = mdir / "Vtb_apb_spi_local"
        sim = subprocess.run([str(sim_bin)], cwd=ROOT, capture_output=True, text=True)
        out = sim.stdout + sim.stderr

        # Extract first failure signature (SVA FAIL, CHECK FAIL, BFM FAIL, APB FAIL, or FAIL)
        sig = "NONE"
        for line in out.splitlines():
            if any(tok in line for tok in ("[SVA FAIL]", "[CHECK FAIL]", "[BFM FAIL]", "[APB FAIL]")):
                sig = line.strip()
                break
        if sig == "NONE":
            for line in out.splitlines():
                if "[FAIL]" in line:
                    sig = line.strip()
                    break

        passed = (sim.returncode == 0) and ("ALL LOCAL TESTS PASSED!" in out)
        return {
            "case": case_name,
            "compiled": True,
            "passed": passed,
            "signature": sig,
            "stdout": out,
        }
    finally:
        shutil.rmtree(mdir, ignore_errors=True)


def main() -> int:
    shutil.rmtree(BUILD_BASE, ignore_errors=True)
    os.makedirs(BUILD_BASE, exist_ok=True)
    results = []

    print("=" * 88, flush=True)
    print(" APB3-to-SPI Master: Clean + 10-Bug Mutation Regression (Verilator)", flush=True)
    print("=" * 88, flush=True)

    # 1. Clean run
    res_clean = run_case("CLEAN")
    results.append(res_clean)
    status_str = "PASS" if res_clean["passed"] else "FAIL"
    print(f"[CLEAN ] Status={status_str:<6} | {BUG_CATALOG['CLEAN']}", flush=True)

    # 2. BUG_1 .. BUG_10 runs
    bugs_caught = 0
    for i in range(1, 11):
        name = f"BUG_{i}"
        res = run_case(name, f"-D{name}")
        results.append(res)
        caught = res["compiled"] and (not res["passed"])
        if caught:
            bugs_caught += 1
        tag = "CAUGHT" if caught else "MISSED"
        print(f"[{name:<6}] Status={tag:<6} | {res['signature'][:90]}", flush=True)

    print("-" * 88, flush=True)
    print(f" CLEAN DUT : {'PASS' if res_clean['passed'] else 'FAIL'}", flush=True)
    print(f" MUTATION  : {bugs_caught}/10 bugs caught", flush=True)
    print("=" * 88, flush=True)

    log_path = ROOT / "local_tb" / "regression_results.log"
    with open(log_path, "w", encoding="utf-8") as f:
        for r in results:
            f.write(f"=== {r['case']} ({BUG_CATALOG[r['case']]}) ===\n")
            f.write(f"compiled={r['compiled']} passed={r['passed']} sig={r['signature']}\n")
            f.write(r["stdout"])
            f.write("\n")

    if not res_clean["passed"] or bugs_caught != 10:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
