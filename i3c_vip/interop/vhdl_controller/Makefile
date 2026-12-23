################################################################################
# Project      : I3C VIP
# File         : Makefile
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : VIP targets against the VHDL controller of the I3C
#                Controller and Target. GHDL converts the VHDL to Verilog,
#                Verilator simulates.
#                Usage: make UVM_HOME=... I3C_RTL_HOME=<directory with rtl.f>
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

export I3C_VIP_HOME ?= $(abspath ../..)
I3C_RTL_HOME ?= $(error Set I3C_RTL_HOME to the directory with rtl.f)
UVM_HOME    ?= $(error Set UVM_HOME to a UVM 2020 tree)
VERILATOR   ?= verilator
GHDL        ?= ghdl
JOBS        ?= 2
BUILD       ?= $(abspath build)
HERE        := $(CURDIR)
TESTS       ?= i2c daa private ccc event pattern random

.PHONY: all build regress clean
all: regress
build: $(BUILD)/obj/sim

$(BUILD)/dut.v: i3c_ctl_wrap.vhd $(wildcard $(I3C_RTL_HOME)/rtl/*.vhd)
	mkdir -p $(BUILD)/ghdl
	cd $(BUILD)/ghdl && for f in $$(cat $(I3C_RTL_HOME)/rtl.f); do $(GHDL) -a --std=08 $(I3C_RTL_HOME)/$$f || exit 1; done
	cd $(BUILD)/ghdl && $(GHDL) -a --std=08 $(HERE)/i3c_ctl_wrap.vhd
	cd $(BUILD)/ghdl && $(GHDL) --synth --std=08 --out=verilog i3c_ctl_wrap > $@

$(BUILD)/obj/sim: $(BUILD)/dut.v $(wildcard *.sv) $(wildcard $(I3C_VIP_HOME)/src/* $(I3C_VIP_HOME)/seq/*)
	$(VERILATOR) --binary --timing -j $(JOBS) --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
	  -Wno-TIMESCALEMOD +define+UVM_NO_DPI +incdir+$(UVM_HOME)/src $(UVM_HOME)/src/uvm_pkg.sv \
	  -f $(I3C_VIP_HOME)/sim/i3c_vip.f $(BUILD)/dut.v i3c_host_pkg.sv i3c_host_if.sv vhdl_ctl_test_pkg.sv vhdl_ctl_top.sv \
	  --top vhdl_ctl_top -CFLAGS "-O0 -std=c++20 -fcoroutines" $(VFLAGS) \
	  -Mdir $(BUILD)/obj -o sim > $(BUILD)/build.log 2>&1

regress: build
	@fail=0; for t in $(TESTS); do \
	  $(BUILD)/obj/sim +UVM_TESTNAME=i3c_ctl_$${t}_test $(ARGS) > $(BUILD)/$$t.log 2>&1; \
	  if grep -q '^UVM_ERROR : *0$$' $(BUILD)/$$t.log && grep -q '^UVM_FATAL : *0$$' $(BUILD)/$$t.log; \
	  then echo "PASS $$t"; else echo "FAIL $$t"; fail=1; fi; done; exit $$fail

clean:
	rm -rf $(BUILD)
