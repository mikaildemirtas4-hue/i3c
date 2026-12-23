################################################################################
# Project      : I3C Controller and Target
# File         : i3c.sdc
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Timing constraints. Port names assume that the design ports are
#                device pins. Adapt the clock period to the project.
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

create_clock -name clk_i -period 8.000 [get_ports clk_i]

# SCL and SDA are asynchronous and enter two or more synchronizer flip-flops.
# The skew between both paths must stay below 2 ns: the target relies on SDA
# changing at least 3 ns after SCL falls. Check it in the timing report.
set_false_path -from [get_ports {scl_i sda_i rst_n_i}]
set_max_delay 6.0 -to [get_ports {sda_o sda_oe}]
