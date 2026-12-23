# I3C Controller and Target 1.0.0

Author and copyright holder: Mikail Demirtaş. (c) 2026, all rights reserved. The source is published for evaluation only. Any other use needs a paid license. Terms: `LICENSE.md` (evaluation), `COMMERCIAL_LICENSE.md` (paid license, draft).

I3C SDR target and controller with legacy I2C support, in portable VHDL. Host bus: AXI4-Lite or APB, or stream ports on the cores.

| Folder | Content |
|---|---|
| `rtl/`, `rtl.f` | Source files and compile order |
| `tb/`, `sim/` | Self-checking test benches, regression scripts, results |
| `syn/` | Constraints and scripts for Vivado, Quartus, Yosys and ECP5 |
| `docs/` | User guide, requirements, synthesis report |
| `docs/do254/` | 16 life cycle data documents for DO-254 projects |

Start with `docs/I3C_Controller_Target_User_Guide.pdf`.

Run the regression with `sim/regress.sh` (NVC 1.16, Python 3, about one minute). For Questa use `vsim -c -do sim/questa/run.do`.

## Before you use it

- The design is not certified. Read `docs/do254/01_phac_supplement.docx` for what the applicant has to add.
- It was not tested on hardware. Trial results of Vivado, Quartus and nextpnr are in `docs/I3C_Controller_Target_Synthesis_Report.docx`.
- The requirements were not compared with the text of the MIPI specification. Open points are in `docs/do254/16_known_issues.docx`.
