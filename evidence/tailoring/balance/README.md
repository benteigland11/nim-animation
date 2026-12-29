# Weight transfer in the west hall

[Mixed wardrobe](street.mp4) · [Matched suits](wide.mp4) · [Fixed floor camera](fixed.mp4) · [Tracking profile](side.mp4) · [Half-speed comparison with capture curves](compare.mp4)

Watch the trailing foot as the planted leg takes the weight. In the [earlier walk](../arm-swing/README.md) the hips moved forward at constant speed and the free foot passed them early. The revised walk lets the pelvis speed up and slow down within each step. The shoe stays behind longer, the knee unfolds later and the rib cage shifts relative to the pelvis. The hall marks, mean speed of 1.064 m/s, steps and arm lengths are unchanged.

Vale wears a cinnamon pullover, Corin a sage shawl jacket and Solt the same blue suit in both takes. The pullover has its own pattern, cloth mass and bending compliance. Ribbed edges follow the simulated neckline, sleeves and hem. The bands are surface details on the moving cloth. They have no separate spring model.

## Read the curves

In the [comparison](compare.mp4), orange is the earlier Solt walk, cyan is the revision and pale blue is the capture. Each cursor follows the same right stride from heel strike to heel strike. The upper graph subtracts steady forward travel from the pelvis. The middle graph measures the right ankle forward of the hip midpoint. The bottom graph subtracts the captured ankle position from each version at every phase. Positive means the ankle is farther forward. The movies run at half speed with each source frame held twice.

| Local measurement | Earlier Solt | Revised Solt | CMU 02_01 |
|---|---:|---:|---:|
| Ankle passes hip midpoint during swing | 77.1% | 81.8% | 82.9% |
| Ankle forward of hip midpoint at 80% | +81.0 mm | −52.5 mm | −70.1 mm |
| Pelvis forward travel around trend, peak to peak | 0 mm | 28.3 mm | 29.6 mm |

The individual captured passes were at 82.5% and 83.3%. One walk gives a useful timing reference. It cannot establish a universal gait. Solt still places the foot farther forward during much of stance. The actors also repeat a fixed cadence. The solver retains the authored shoe pivots and solves knee positions for each leg length. It does not solve balance from ground reaction forces.

[Previous](previous.csv) and [current](current.csv) traces sample 401 phases per actor before uniform actor scaling. The shoulder column is the rig's bank control. Measured shoulder motion also includes the clavicles. The [capture trace](reference.csv) normalizes the leg length to Solt's local 807 mm. Lift in the engine tables is absolute hip height, while the reference lift is relative to the fitted height trend.

## Provenance and verification

[reference.py](reference.py) reads the [Carnegie Mellon walk 02_01 BVH conversion](https://github.com/una-dinosauria/cmu-mocap/blob/master/data/002/02_01.bvh). It discards the setup pose, evaluates joint rotations down the skeleton and aligns travel to +Z. The right heel origin is estimated at sample 73 with a 131.5-sample stride. The pelvis and torso fits remove the constant and linear terms. Alternating channels use odd harmonics, and channels repeating each step use even harmonics. The engine uses rounded dominant terms, scaled or blended to suit its own rig. The ankle reference averages two complete strides without fitting a sinusoid.

The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217.

The [suit](clearance.csv) and [mixed wardrobe](street-clearance.csv) checks measure mesh gaps in millimetres on all 96 frame centres per actor. The smallest hand-to-trouser gaps were 14.00 mm and 16.44 mm respectively. The smallest outer shell to trouser or seat gaps were 7.71 mm and 4.36 mm. These checks cover the main panels at frame centres. Bindings and motion between samples remain unchecked. The unchanged Solt rig uses the same clearance samples in both files. Tests also sample the analytical contact anchors at 480 Hz. Maximum drift between adjacent planted samples was under 0.001 mm.

The [mixed wardrobe](street-hands.csv) and [suit](hands.csv) hand traces include both palms and the opposite ankles. For each wardrobe, all 22 complete forward peaks landed on the same film frame as the opposite ankle. The largest one-frame change in lateral hand tilt was under one degree. The 24 fps sampling can hide smaller differences in timing.

## Rebuild from the repository root

The saved CSV files and profile clips suffice for the chart. It uses Pillow, DejaVu Sans and FFmpeg. To repeat the reference extraction, download the linked BVH and run `python3 evidence/tailoring/balance/reference.py /path/to/02_01.bvh` with NumPy and SciPy.

```sh
./sculpt show stride-balance
./sculpt test stride-balance
./sculpt test pullover
out=build/stride
mkdir -p "$out"
nim c -d:release --path:src -o:"$out/render" examples/outskirts/passage.nim
nim c -d:release --path:src -o:"$out/check" examples/outskirts/passage_check.nim
nim c -d:release --path:src -o:"$out/arms" examples/outskirts/arm_study.nim
"$out/arms" > "$out/hands.csv"
STREET_CLOTHES=1 "$out/arms" > "$out/street-hands.csv"
"$out/render" "$out/side" 800 5 9 profile
FIXED_CAMERA=1 "$out/render" "$out/fixed" 800 3 7 profile
"$out/render" "$out/wide" 800 4 14
STREET_CLOTHES=1 "$out/render" "$out/street" 800 4 14
for view in wide side fixed street; do
  ffmpeg -v error -y -framerate 24 -i "$out/$view/%04d.ppm" -c:v libx264 \
    -threads 6 -crf 13 -pix_fmt yuv420p -movflags +faststart "$out/$view.mp4"
done
for i in 0 1 2; do "$out/check" "$i" --balance; done | awk 'NR==1||!/^actor,/' > "$out/current.csv"
for i in 0 1 2; do "$out/check" "$i" --uniform; done | awk 'NR==1||!/^actor,/' > "$out/previous.csv"
for i in 0 1 2; do "$out/check" "$i"; done | awk 'NR==1||!/^actor,/' > "$out/clearance.csv"
for i in 0 1 2; do STREET_CLOTHES=1 "$out/check" "$i"; done | awk 'NR==1||!/^actor,/' > "$out/street-clearance.csv"
python3 evidence/tailoring/balance/compare.py
```

The last command uses the saved files alongside the script and the archived arm-swing profile. The rebuild commands place new takes in the build directory for separate review.
