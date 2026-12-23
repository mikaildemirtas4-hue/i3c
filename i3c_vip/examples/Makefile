################################################################################
# Project      : I3C VIP
# File         : Makefile
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Builds and runs the examples with Verilator.
#                Usage: make UVM_HOME=/path/to/uvm
#                One example: make run-dut_target UVM_HOME=/path/to/uvm
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

export I3C_VIP_HOME ?= $(abspath ..)
UVM_HOME  ?= $(error Set UVM_HOME to a UVM 2020 tree)
VERILATOR ?= verilator
BUILD     ?= build
JOBS      ?= 4

EXAMPLES       := dut_target dut_controller recipes
dut_target_SRC     := dut_target/my_i3c_target.sv
dut_controller_SRC := dut_controller/my_i3c_controller.sv
recipes_SRC        :=

.PHONY: all clean $(addprefix run-,$(EXAMPLES))
all: $(addprefix run-,$(EXAMPLES))

$(addprefix run-,$(EXAMPLES)): run-%: $(BUILD)/%/sim
	cd $(BUILD)/$* && ./sim > run.log 2>&1; \
	grep -E '^UVM_(ERROR|FATAL)' run.log; \
	grep -qE '^UVM_ERROR : +0$$' run.log && grep -qE '^UVM_FATAL : +0$$' run.log && echo "$*: PASS"

.SECONDEXPANSION:
.PRECIOUS: $(BUILD)/%/sim
$(BUILD)/%/sim: %/tb_top.sv %/my_test_pkg.sv $$($$*_SRC) $(wildcard ../src/* ../seq/*)
	mkdir -p $(BUILD)/$*
	$(VERILATOR) --binary --timing -j $(JOBS) --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
	  -Wno-TIMESCALEMOD +define+UVM_NO_DPI \
	  +incdir+$(UVM_HOME)/src $(UVM_HOME)/src/uvm_pkg.sv -f ../sim/i3c_vip.f \
	  $*/my_test_pkg.sv $($*_SRC) $*/tb_top.sv --top tb_top --coverage-user \
	  -CFLAGS "-O0 -std=c++20 -fcoroutines" $(VFLAGS) -Mdir $(BUILD)/$*/obj -o $(abspath $(BUILD))/$*/sim \
	  > $(BUILD)/$*/build.log 2>&1

clean:
	rm -rf $(BUILD)
