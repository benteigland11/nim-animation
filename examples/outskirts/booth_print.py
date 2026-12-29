"""Expose three portraits on warm black-and-white stock and animate the feed."""
from pathlib import Path
import json
import sys

import cv2 as cv
import numpy as np

cv.setNumThreads(2)


def bytes8(x):
    return np.clip(x + .5, 0, 255).astype(np.uint8)


def contact(folder, frames, rng):
    # Use the shutter instants, without the flare reaching our viewing lens.
    paper = np.full((1170, 2720, 3), [220, 235, 243], np.float32)
    for i, frame in enumerate(frames):
        source = cv.imread(str(folder / f"{frame:04}.ppm"))
        assert source.shape == (1080, 1920, 3)
        y = cv.transform(source[:, 540:1380].astype(np.float32), np.array([[.10, .55, .35]]))
        y += .29 * (y - cv.GaussianBlur(y, (0, 0), 2))
        density = np.interp(y, [0, 22, 86, 162, 222, 255], [10, 16, 80, 158, 221, 235])
        x = 60 + 880 * i
        paper[40:1120, x:x+840] = density[..., None] * [.946, .994, 1.018] + [3, 1, 0]
    grain = rng.standard_normal(paper.shape[:2], dtype=np.float32)
    paper += (grain * 2.5 + 3 * cv.GaussianBlur(grain, (5, 5), .95))[..., None]
    return bytes8(paper)


def machine(rng):
    """Dark hammered enamel, satin metal slot and a worn rolled edge."""
    y, x = np.mgrid[-600:600, -1050:1050].astype(np.float32)
    rough = rng.normal(0, 1, x.shape).astype(np.float32)
    pebbles = cv.GaussianBlur(rough, (11, 11), 1.9)
    grain = 1.5 * rough + 12 * (pebbles - np.roll(pebbles, 2, axis=0))
    light = np.exp(-((x+510)/1000)**2 - ((y+270)/780)**2)
    paint = (grain + 21 + 31*light)[..., None] * [1, .94, .81]
    dist = np.hypot(np.maximum(abs(x)-868, 0), y+395)
    shine = 1 + .55 * np.sin(.003*x + 1.8) + .09*np.cos(.016*x)
    brush = 5 * cv.blur(rough, (39, 1)) + rng.normal(0, .9, (1200, 1))
    edge = np.interp(dist, [0, 14, 16, 19, 23, 30, 32, 35, 38, 41, 46],
                     [3, 6, 39, 92, 77, 66, 114, 126, 24, 10, 18])
    steel = ((edge*shine+brush)*(1-.49*(y > -395)))[..., None] * [.89, .96, 1]
    return bytes8(np.where((dist < 46)[..., None], steel, paint))


def feed(t):
    # A short acceleration, driven section, then the trailing edge clears the rollers.
    u = np.clip(t / .96, 0, 1)
    return (u - np.sin(2*np.pi*u)*.085 + .002*np.sin(16*np.pi*u)) * 796


def reveal(bg, strip, index):
    t = index / 24
    after = max(t-.96, 0)
    travel = feed(t) + 11*np.exp(-11*after)*np.sin(31*after)
    width, height = 1660, 714
    bend = np.sin(np.pi*min(t/.96, 1))
    tilt = .0075 * travel / 796 + .002*bend + .003*np.exp(-6*after)*np.sin(23*after)
    # Work on the paper locally. Its shadow is offset on the metal behind it.
    top = 205 + travel-height
    matrix = cv.getRotationMatrix2D((width/2, height/2), np.degrees(tilt), 1)
    matrix[:, 2] += [220 + 4*bend, top]
    card = cv.warpAffine(strip, matrix, (2100, 1200), borderMode=cv.BORDER_REPLICATE)
    mask = cv.warpAffine(np.full((height, width), 255, np.uint8), matrix, (2100, 1200))
    mask[:205] = 0
    blur = cv.GaussianBlur(cv.resize(mask, (525, 300)), (25, 25), 3.8)
    shadow = cv.resize(np.roll(blur, (6, 2), (0, 1)), (2100, 1200))
    out = cv.multiply(bg, cv.merge([1-shadow.astype(np.float32)*.003]*3), dtype=cv.CV_8U)
    y = np.arange(1200, dtype=np.float32)[:, None]
    x = np.arange(2100, dtype=np.float32)[None, :]
    diffuse = 1 - .89*np.exp(-np.maximum(0, y-205)/28) - .078*((x-880)/1050)**2
    highlight = 13*np.exp(-((y-260-.19*x+44*t+70*bend)/104)**2)
    card = bytes8(card * diffuse[..., None] + highlight[..., None])
    # Integrate vertical paper motion over a fraction of the frame.
    smear = max(1, round((feed(t+.0078)-feed(t-.0078))))
    if smear > 1:
        card = cv.blur(card, (1, smear))
        mask = cv.blur(mask, (1, smear))
        mask[:205] = 0
    a = mask[..., None].astype(np.float32)/255
    image = bytes8(out*(1-a) + card*a)
    # Small physical push towards the portraits as the print settles.
    zoom = 1+.030*t
    move = cv.getRotationMatrix2D((1050, 600), -.62+.22*t, zoom)
    move[:, 2] += [-90-4*t, -60 + 24*np.exp(-t*1.95)]
    return cv.warpAffine(image, move, (1920, 1080), flags=cv.INTER_CUBIC)


if __name__ == "__main__":
    work, still = map(Path, sys.argv[1:3])
    rng = np.random.default_rng(30112198)
    events = json.loads((work / "events.json").read_text())["impacts"]
    shutters = [e["tick"] // 2000 for e in events if e["id"] == "shutter"]
    if len(shutters) != 3:
        raise ValueError("The strip needs three exposures")
    paper = contact(work / "print", shutters, rng)
    if not cv.imwrite(str(still), paper):
        raise IOError(still)
    strip = cv.resize(paper, (1660, 714), interpolation=cv.INTER_AREA)
    back = machine(rng)
    for i in (list(map(int, sys.argv[3:])) or range(60)):
        path = work / "film" / f"{240+i:04}.ppm"
        if not cv.imwrite(str(path), reveal(back, strip, i)):
            raise IOError(path)
