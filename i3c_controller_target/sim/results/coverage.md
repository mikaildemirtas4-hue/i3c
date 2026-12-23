| File | Statement lines | Covered | Decision lines | Covered |
|---|---|---|---|---|
| i3c_axil_slave.vhd | 18 | 18 | 9 | 9 |
| i3c_bus_mon.vhd | 69 | 69 | 29 | 29 |
| i3c_controller_apb.vhd | 4 | 4 | 0 | 0 |
| i3c_controller_core.vhd | 382 | 382 | 97 | 97 |
| i3c_controller_regs.vhd | 115 | 115 | 19 | 19 |
| i3c_ctrl_bit.vhd | 113 | 113 | 30 | 30 |
| i3c_fifo.vhd | 16 | 16 | 9 | 9 |
| i3c_rst_sync.vhd | 2 | 2 | 2 | 2 |
| i3c_target_apb.vhd | 4 | 4 | 0 | 0 |
| i3c_target_ccc.vhd | 104 | 104 | 35 | 34 |
| i3c_target_core.vhd | 325 | 325 | 102 | 102 |
| i3c_target_regs.vhd | 81 | 81 | 14 | 14 |
| **Total** | 1233 | 1233 | 346 | 345 |

## Items not covered

| Location | Kind | Source |
|---|---|---|
| i3c_target_ccc.vhd:298 | decision 50 % | `if G_BCR(2) = '1' then` |
