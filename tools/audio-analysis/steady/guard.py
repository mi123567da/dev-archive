def _speech_pitch(f0):
    """Retain unvoiced regions and smooth only local RMVPE glitches (10 ms frames)."""
    pitch = f0.copy()
    voiced = np.flatnonzero(pitch > 0)
    gaps = np.diff(voiced)
    for k in np.flatnonzero((gaps > 1) & (gaps <= 3)):
        a, b = voiced[k:k + 2]
        if 0.84 < pitch[a] / pitch[b] < 1.19:
            pitch[a + 1:b] = np.linspace(pitch[a], pitch[b], b - a + 1)[1:-1]
    left, mid, right = pitch[:-2], pitch[1:-1], pitch[2:]
    voiced3 = (left > 0) & (mid > 0) & (right > 0)
    target = (left + right) * 0.5
    spike = voiced3 & (np.abs(left - right) < 0.12 * target) & (np.abs(mid - target) > 0.12 * target)
    mid[spike] = target[spike]
    result = pitch.copy()
    local = voiced3 & (np.abs(left - mid) < 0.14 * mid) & (np.abs(right - mid) < 0.14 * mid)
    result[1:-1][local] = (0.22 * left + 0.56 * mid + 0.22 * right)[local]
    return result
