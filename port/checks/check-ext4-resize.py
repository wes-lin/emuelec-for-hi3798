#!/usr/bin/env python3
"""Compatibility entry point for the SDK-owned image utility."""
import os
from pathlib import Path
import runpy

sdk = Path(os.environ.get("HISTB_KERNEL_612_SDK", os.environ.get("HISTB_SDK_ROOT",
    Path(__file__).resolve().parents[3] / "HiSTBLinuxV100R005C00SPC060-6.12")))
tool = sdk / "scripts/images/ext4_resize.py"
# Legacy SDKs also use the common host utility from the 6.12 sibling.
if not tool.is_file():
    tool = Path(__file__).resolve().parents[3] / "HiSTBLinuxV100R005C00SPC060-6.12/scripts/images/ext4_resize.py"
if not tool.is_file():
    raise SystemExit("Missing common SDK image utility: " + str(tool))
globals().update(runpy.run_path(str(tool), run_name=__name__))
