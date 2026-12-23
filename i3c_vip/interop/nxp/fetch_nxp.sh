#!/bin/sh
################################################################################
# Project      : I3C VIP
# File         : fetch_nxp.sh
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Downloads the NXP I3C slave RTL. The RTL is not part of
#                this package. It is Copyright NXP B.V. under a BSD 3-clause
#                license, see nxp_rtl/license.
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

set -e
cd "$(dirname "$0")"
[ -d nxp_rtl ] || git clone --depth 1 https://github.com/NXP/i3c-slave-design nxp_rtl
[ -d nxp_rtl/unzipped/src ] || (cd nxp_rtl && unzip -o -q i3c_nxp_free_license_slave.zip -d unzipped)
ls nxp_rtl/unzipped/src/i3c_auton_wrap_full.v
