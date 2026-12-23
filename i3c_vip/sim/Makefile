################################################################################
# Project      : I3C VIP
# File         : Makefile
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Self-test with Verilator 5.054 or later. Needs UVM_HOME and
#                the z3 solver. For Questa see questa.do.
#                Usage: make UVM_HOME=/path/to/uvm
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

export I3C_VIP_HOME ?= $(abspath ..)
UVM_HOME  ?= $(error Set UVM_HOME to a UVM 2020 tree)
VERILATOR ?= verilator
BUILD     ?= build
# WAVES=1 compiles waveform support in; then run the simulation with +WAVES.
# Use another BUILD directory for it, because make does not notice the change.
WAVES     ?= 0
SRC := $(wildcard $(I3C_VIP_HOME)/src/* $(I3C_VIP_HOME)/seq/* $(I3C_VIP_HOME)/tests/* $(I3C_VIP_HOME)/tb/i3c_selftest_top.sv)

.PHONY: all build regress clean
all: regress
build: $(BUILD)/obj/sim

$(BUILD)/obj/sim: $(SRC)
	mkdir -p $(BUILD)
	$(VERILATOR) --binary --timing -j 4 --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
	  -Wno-TIMESCALEMOD $(if $(filter 1,$(WAVES)),--trace) +define+UVM_NO_DPI +incdir+$(UVM_HOME)/src $(UVM_HOME)/src/uvm_pkg.sv \
	  -f i3c_vip.f +incdir+$(I3C_VIP_HOME)/tests $(I3C_VIP_HOME)/tests/i3c_test_pkg.sv \
	  $(I3C_VIP_HOME)/tb/i3c_selftest_top.sv --top i3c_selftest_top --coverage-user \
	  -CFLAGS "-O0 -std=c++20 -fcoroutines" -Mdir $(BUILD)/obj -o sim > $(BUILD)/build.log 2>&1

regress: build
	python3 run.py --sim $(BUILD)/obj/sim --out $(BUILD)/results

clean:
	rm -rf $(BUILD)
