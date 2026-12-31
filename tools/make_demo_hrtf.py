"""Rebuild the two tiny, synthetic demo banks using the core SOFA compiler."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

import netCDF4
import numpy as np


def write_axes(path, rate):
    with netCDF4.Dataset(path, "w") as ds:
        ds.Conventions = "SOFA"
        ds.Version = "1.0"
        ds.SOFAConventions = "SimpleFreeFieldHRIR"
        ds.SOFAConventionsVersion = "1.0"
        ds.DataType = "FIR"
        ds.RoomType = "free field"
        ds.DatabaseName = "Kokoro synthetic six-axis demo"
        ds.License = "MIT"
        for name, length in dict(I=1, E=1, C=3, R=2, M=6, N=3).items():
            ds.createDimension(name, length)

        def put(name, dims, data):
            v = ds.createVariable(name, "f8", tuple(dims))
            v[:] = np.asarray(data).reshape(v.shape)
            if "C" in dims and name != "ListenerUp":
                v.Type = "cartesian"
                v.Units = "metre"
            return v

        put("ListenerPosition", "IC", [0, 0, 0])
        put("ListenerView", "IC", [1, 0, 0])
        put("ListenerUp", "IC", [0, 0, 1])
        put("ReceiverPosition", "RCI", [[0, 0.09, 0], [0, -0.09, 0]])
        put("EmitterPosition", "ECI", [0, 0, 0])
        put("SourcePosition", "MC", [[1, 0, 0], [-1, 0, 0], [0, 1, 0],
                                    [0, -1, 0], [0, 0, 1], [0, 0, -1]])
        put("Data.SamplingRate", "I", [rate]).Units = "hertz"
        delay = round(rate * 0.0005)
        put("Data.Delay", "MR", [[0, 0], [0, 0], [0, delay], [delay, 0], [0, 0], [0, 0]])
        near, far = [0.88, 0, 0], [0.25, 0.12, 0.04]
        put("Data.IR", "MRN", [[[0.7, 0, 0]] * 2, [[0.45, 0.18, 0.04]] * 2,
                               [near, far], [far, near],
                               [[0.68, 0, -0.08]] * 2, [[0.56, 0.10, 0]] * 2])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", type=Path, help="path to kokoro/tools/hrtf/compile_sofa.py")
    args = parser.parse_args()
    output = Path(__file__).resolve().parents[1] / "demo/audio"
    with tempfile.TemporaryDirectory() as tmp:
        for rate in (44100, 48000):
            source = Path(tmp) / f"axes_{rate}.sofa"
            write_axes(source, rate)
            subprocess.run([sys.executable, args.compiler, source, output / f"axes_{rate}.khrtf"],
                           check=True)
