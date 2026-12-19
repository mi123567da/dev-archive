"""Create the final low-material test case while retaining the camera/flash zone."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_frame_test_large_opening as frame


# The source camera opening spans roughly Z=-73.8..-35.1 mm.  Starting the
# large window at Z=-28 mm leaves about 7 mm of solid material between the
# camera/flash zone and the material-saving opening.
frame.OUTPUT_STEM = "K80pro_case_frame_test_camera_outline"
frame.OBJECT_NAME = "K80pro_Frame_Test_Camera_Outline"
frame.HOLE_HALF_WIDTH_MM = 30.0
frame.HOLE_HALF_HEIGHT_MM = 49.0
frame.HOLE_CENTER_Z_MM = 21.0
frame.HOLE_CORNER_RADIUS_MM = 8.0


if __name__ == "__main__":
    frame.main()
