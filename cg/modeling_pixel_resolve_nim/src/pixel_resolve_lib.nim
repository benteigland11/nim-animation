## Cartesian raster, origin at the top left, +X right, +Y down.
## Depth increases away from the viewer. Samples are row-major, in linear light.

func resolve2x*(width, height: int, rgba: var seq[array[4, float32]],
                labels: var seq[uint32], depth: var seq[float32]) =
  ## Reduce an even, positive width x height raster in place. RGB must be
  ## premultiplied for translucent pixels. Each output receives the area
  ## average and the most frequent label. Equal counts prefer the nearest
  ## hit, then scan order. Label zero is background. Depth units are arbitrary
  ## but consistent, positive on hits. Always copy depth from a winning hit.
  if width <= 0 or height <= 0 or width mod 2 != 0 or height mod 2 != 0 or
      rgba.len div width != height or rgba.len mod width != 0 or
      labels.len != rgba.len or depth.len != rgba.len:
    raise newException(ValueError, "Expected three matching even-sized rasters")
  var dst = 0
  for y in countup(0, height-2, 2):
    for x in countup(0, width-2, 2):
      let i = y*width+x
      let taps = [i, i+1, i+width, i+width+1]
      var best = i
      var votes = 0
      var mean: array[4, float32]
      for j in taps:
        for k in 0..3: mean[k] += rgba[j][k]*0.25'f32
        var count = 0
        for t in taps: count += ord(labels[t] == labels[j])
        if count > votes or (count == votes and labels[j] != 0 and
                             (labels[best] == 0 or depth[j] < depth[best])):
          best = j
          votes = count
      # Every unread tap is ahead of dst, even on the first scanline.
      rgba[dst] = mean
      labels[dst] = labels[best]
      depth[dst] = depth[best]
      inc dst
  rgba.setLen(dst)
  labels.setLen(dst)
  depth.setLen(dst)
