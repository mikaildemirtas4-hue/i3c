################################################################################
# Project      : I3C VIP
# File         : Makefile
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : VIP against the NXP I3C slave.
#                Usage: ./fetch_nxp.sh, then make UVM_HOME=...
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

export I3C_VIP_HOME ?= $(abspath ../..)
UVM_HOME  ?= $(error Set UVM_HOME to a UVM 2020 tree)
VERILATOR ?= verilator
NXP_SRC   ?= nxp_rtl/unzipped/src
BUILD     ?= build
JOBS      ?= 2
MAKEOPTS  ?=
TESTS     := i2c daa private ccc event error mixed
NXP_FILES := $(addprefix $(NXP_SRC)/, CLOCK_SOURCE.v sync_support.v sync_autonomous.v \
  i3c_exit_detector.v i3c_reset_detector.v i3c_daa_slave.v i3c_ccc_slave.v \
  i3c_sdr_slave_engine.v i3c_slow_counters.v i3c_slave_wrapper.v i3c_autonomous_reg.v \
  i3c_auton_wrap_full.v)

.PHONY: regress clean
regress: $(BUILD)/obj/sim
	@fail=0; for t in $(TESTS); do \
	  timeout 30 $(BUILD)/obj/sim +UVM_TESTNAME=nxp_$${t}_test +UVM_NO_RELNOTES > $(BUILD)/$$t.log 2>&1; rc=$$?; \
	  if [ $$rc -eq 0 ] && grep -q '^UVM_ERROR : *0$$' $(BUILD)/$$t.log && \
	     grep -q '^UVM_FATAL : *0$$' $(BUILD)/$$t.log; then echo "PASS $$t"; \
	  else echo "FAIL $$t"; fail=1; fi; done; exit $$fail

$(BUILD)/obj/sim: nxp_interop_top.sv nxp_interop_pkg.sv $(wildcard $(I3C_VIP_HOME)/src/* $(I3C_VIP_HOME)/seq/*)
	mkdir -p $(BUILD)
	$(VERILATOR) --binary --timing -j $(JOBS) --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
	  -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN +define+UVM_NO_DPI +incdir+$(UVM_HOME)/src \
	  $(UVM_HOME)/src/uvm_pkg.sv -f $(I3C_VIP_HOME)/sim/i3c_vip.f nxp_interop_pkg.sv \
	  +incdir+$(NXP_SRC) $(NXP_SRC)/i3c_params.v $(NXP_FILES) nxp_interop_top.sv --top nxp_interop_top \
	  -CFLAGS "-O0 -std=c++20 -fcoroutines" $(MAKEOPTS) -Mdir $(BUILD)/obj -o sim > $(BUILD)/build.log 2>&1

clean:
	rm -rf $(BUILD)
