#!/usr/bin/env python3
"""gen_dicom.py — generate a synthetic multi-frame CT-style DICOM file of a target size.

Usage: python scripts/gen_dicom.py <small|medium|large> <size_MiB> [--seed N] [--force]
Writes data/dicom/<class>/ct_<class>.dcm (relative to the project root).
Pixel data is seeded random 12-bit values in 16-bit words (incompressible).
UIDs are derived from the seed, so the same seed gives the same file.
Valid DICOM Part-10 file readable by pydicom, but NOT clinically meaningful.
"""
import argparse, hashlib, sys
from pathlib import Path
import numpy as np
import pydicom
from pydicom.dataset import FileDataset, FileMetaDataset
from pydicom.uid import (CTImageStorage, ExplicitVRLittleEndian,
                         PYDICOM_IMPLEMENTATION_UID, generate_uid)

ROWS = COLS = 512
FRAME_BYTES = ROWS * COLS * 2          # 16-bit pixels

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("size_class", choices=["small", "medium", "large"])
    ap.add_argument("size_mib", type=float)
    ap.add_argument("--seed", type=int, default=12345)
    ap.add_argument("--force", action="store_true")
    a = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    out = root / "data" / "dicom" / a.size_class / f"ct_{a.size_class}.dcm"
    if out.exists() and not a.force:
        sys.exit(f"{out} exists. Use --force to overwrite.")
    out.parent.mkdir(parents=True, exist_ok=True)

    frames = max(1, round(a.size_mib * 1024 * 1024 / FRAME_BYTES))
    rng = np.random.default_rng(a.seed)
    pixels = rng.integers(0, 4096, size=frames * ROWS * COLS, dtype=np.uint16)

    ent = [str(a.seed), a.size_class]
    sop = generate_uid(entropy_srcs=ent + ["sop"])
    fm = FileMetaDataset()
    fm.MediaStorageSOPClassUID = CTImageStorage
    fm.MediaStorageSOPInstanceUID = sop
    fm.TransferSyntaxUID = ExplicitVRLittleEndian
    fm.ImplementationClassUID = PYDICOM_IMPLEMENTATION_UID

    ds = FileDataset(str(out), {}, file_meta=fm, preamble=b"\0" * 128)
    ds.SOPClassUID = CTImageStorage
    ds.SOPInstanceUID = sop
    ds.Modality = "CT"
    ds.PatientName = "SYNTHETIC^TEST"
    ds.PatientID = f"SYN-{a.size_class.upper()}"
    ds.StudyInstanceUID = generate_uid(entropy_srcs=ent + ["study"])
    ds.SeriesInstanceUID = generate_uid(entropy_srcs=ent + ["series"])
    ds.NumberOfFrames = frames
    ds.SamplesPerPixel = 1
    ds.PhotometricInterpretation = "MONOCHROME2"
    ds.Rows, ds.Columns = ROWS, COLS
    ds.BitsAllocated, ds.BitsStored, ds.HighBit = 16, 12, 11
    ds.PixelRepresentation = 0
    ds.RescaleIntercept, ds.RescaleSlope = "-1024", "1"
    ds.PixelData = pixels.tobytes()
    ds["PixelData"].VR = "OW"
    del pixels
    ds.save_as(out, enforce_file_format=True)

    h = hashlib.sha256()
    with open(out, "rb") as f:
        for blk in iter(lambda: f.read(1 << 20), b""):
            h.update(blk)
    print(f"{out}\n  frames={frames}  size={out.stat().st_size} bytes "
          f"({out.stat().st_size/2**20:.2f} MiB)\n  sha256={h.hexdigest()}")

if __name__ == "__main__":
    main()
