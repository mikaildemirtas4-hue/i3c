# I3C VIP

SystemVerilog and UVM verification IP for MIPI I3C Basic v1.1.1 (SDR mode) and legacy I2C.
Version 1.0.0. Author: Mikail Demirtaş.

The VIP contains a controller agent, target agents, a passive monitor, a protocol checker with
35 rules, a scoreboard, functional coverage and a register adapter.

## Quick start

Requirements: Verilator 5.054, a UVM 2020 library, Python 3 and the `z3` solver. For Questa, see chapter 3
of the user guide.

```sh
cd sim
make regress UVM_HOME=/path/to/uvm
```

`examples/dut_target` and `examples/dut_controller` are complete testbenches for a target and a
controller design.

## Contents

| Directory | Content |
|---|---|
| `src/`, `seq/` | VIP source and sequence library |
| `tests/`, `tb/`, `sim/` | Self-test suite and simulation scripts |
| `examples/` | Example testbenches |
| `interop/` | Testbenches with other I3C designs |
| `docs/` | [User guide](docs/I3C_VIP_User_Guide.pdf) |
| `docs/do254/` | Supporting data for DO-254 projects |

## Limitations

- HDR data modes, controller role handoff, group addressing, timing control and multi-lane
  transfers are not supported.
- Without a license for covergroups, compile with `I3C_NO_COVERGROUPS`. Functional coverage is then not
  available.

The verification status is in chapter 15 of the user guide.

## License

Copyright (c) 2026 Mikail Demirtaş. All rights reserved.

The source is available for evaluation under the terms of [LICENSE.md](LICENSE.md). It is not open source
software. Use in a project or product requires a paid license, see
[COMMERCIAL_LICENSE.md](COMMERCIAL_LICENSE.md).
