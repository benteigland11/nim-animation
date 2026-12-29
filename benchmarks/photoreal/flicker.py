"""Compare two matching frame ranges after registering camera motion.

Requires numpy and opencv-python. Choose one roughly rigid, textured region
at one depth, clear of cuts and occlusions. Results include real lighting and
pose changes. Check sharpness and inspect the motion alongside these numbers.
"""
import argparse
from pathlib import Path

import cv2 as cv
import numpy as np


def motion(centre, neighbour):
    """Estimate translation, rotation and uniform zoom on the reference only."""
    # Avoid optical-flow windows dominated by extrapolated crop borders.
    margin = min(16, min(centre.shape) // 6)
    mask = np.zeros_like(centre)
    mask[margin:-margin, margin:-margin] = 255
    points = cv.goodFeaturesToTrack(centre, 300, 0.001, 5, mask=mask)
    if points is not None and len(points) >= 6:
        nxt, status, _ = cv.calcOpticalFlowPyrLK(
            centre, neighbour, points, None, winSize=(25, 25), maxLevel=2)
        ok = status.ravel().astype(bool)
        if ok.sum() >= 6:
            matrix, inliers = cv.estimateAffinePartial2D(
                points[ok], nxt[ok], ransacReprojThreshold=0.8)
            if matrix is not None and inliers.sum() >= max(6, 0.5 * ok.sum()):
                return matrix
    raise ValueError("Cannot track region reliably. Choose a larger rigid surface.")


def translation(centre, neighbour):
    """Fit a small shift on repeating patterns with few unique corners."""
    try:
        fit, matrix = cv.findTransformECC(
            centre, neighbour, np.eye(2, 3, dtype='f'), cv.MOTION_TRANSLATION,
            (cv.TERM_CRITERIA_COUNT | cv.TERM_CRITERIA_EPS, 30, 1e-6))
    except cv.error as exc:
        raise ValueError("Cannot register translation reliably") from exc
    if not fit >= 0.98:
        raise ValueError("Poor translation fit. Check the crop and camera motion.")
    return matrix


def measure(triplet, register=motion):
    before, centre, after = triplet
    h, w = centre[0].shape
    guides = [cv.GaussianBlur(pair[0], (9, 9), 2) for pair in triplet]
    left, right = [register(guides[1], guides[i]) for i in (0, 2)]

    def warp(image, matrix):
        return cv.warpAffine(image.astype('f'), matrix, (w, h),
                             flags=cv.INTER_CUBIC | cv.WARP_INVERSE_MAP)

    mask = np.zeros((h, w), dtype='f')
    mask[3:-3, 3:-3] = 1
    valid = (mask > 0) & (warp(mask, left) >= 0.999) & (warp(mask, right) >= 0.999)
    if valid.mean() < 0.6:
        raise ValueError("Insufficient overlap between frames")

    def rms(signal):
        return np.sqrt(np.mean(np.square(signal[valid])))

    def metrics(a, b, c):
        mid = b.astype('f')
        residual = mid - (warp(a, left) + warp(c, right)) / 2
        dx = cv.Sobel(mid, -1, 1, 0) / 8
        dy = cv.Sobel(mid, -1, 0, 1) / 8
        return rms(residual), np.hypot(rms(dx), rms(dy)), mid[valid].mean()

    return [metrics(*images) for images in zip(before, centre, after)]


def frames(path, first, past, rect):
    x, y, w, h = rect
    movie = cv.VideoCapture(str(path)) if path.is_file() else None
    try:
        if movie is not None:
            for _ in range(first):
                if not movie.grab():
                    raise ValueError(f"Cannot reach frame {first} in {path}")
        for i in range(first, past):
            image = movie.read()[1] if movie is not None else cv.imread(str(path / f"{i:04}.ppm"))
            if image is None or x + w > image.shape[1] or y + h > image.shape[0]:
                raise ValueError(f"Missing frame or invalid region in {path} at {i}")
            yield cv.cvtColor(image[y:y+h, x:x+w], cv.COLOR_BGR2GRAY)
    finally:
        if movie is not None:
            movie.release()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("first", type=int)
    parser.add_argument("past", type=int)
    parser.add_argument("--translation", action="store_true",
                        help="Fit translation only for a pattern with no zoom or rotation")
    parser.add_argument("--rect", nargs=4, required=True, type=int, metavar=("X", "Y", "W", "H"))
    args = parser.parse_args()
    if (args.first < 0 or args.past < args.first + 3 or min(args.rect[:2]) < 0
            or min(args.rect[2:]) < 32):
        parser.error("Provide at least three frames and a region of at least 32 by 32 pixels")
    cv.setNumThreads(1)
    window, scores = [], []
    for pair in zip(*(frames(p, args.first, args.past, args.rect)
                      for p in (args.reference, args.candidate))):
        window.append(pair)
        if len(window) == 3:
            scores.append(measure(window, translation if args.translation else motion))
            window.pop(0)
    print("Median 8-bit midpoint error, edge strength and brightness")
    for label, row in zip(("reference", "candidate"), np.median(scores, axis=0)):
        print(label, *(round(float(v), 3) for v in row))
