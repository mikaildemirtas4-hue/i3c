//------------------------------------------------------------------------------
// Project      : I3C VIP
// File         : i3c_vip.f
// Author       : Mikail Demirtaş
// Created      : 2026-12-22
// Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
// License      : Evaluation license, see LICENSE.md
// Description  : File list of the VIP in compile order. Set I3C_VIP_HOME to
//                the package root.
//------------------------------------------------------------------------------
// Version  Date        Author               Change
// 1.0.0    2026-12-22  Mikail Demirtaş      First release
//------------------------------------------------------------------------------

+incdir+${I3C_VIP_HOME}/src
+incdir+${I3C_VIP_HOME}/seq
${I3C_VIP_HOME}/src/i3c_if.sv
${I3C_VIP_HOME}/src/i3c_bus.sv
${I3C_VIP_HOME}/src/i3c_vip_pkg.sv
