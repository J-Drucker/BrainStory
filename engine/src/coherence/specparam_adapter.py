"""Private stdin/stdout adapter for specparam 2.0.0rc7. No plots or file writes."""
import contextlib
import json
import sys

import numpy as np
import specparam
from specparam import SpectralModel

request = json.load(sys.stdin)
settings = request["settings"]
if specparam.__version__ != "2.0.0rc7":
    raise RuntimeError("This adapter requires specparam==2.0.0rc7")
freqs = np.asarray(request["frequencies"], dtype=float)
power = np.asarray(request["power"], dtype=float)
# Pass LINEAR frequencies/power. Specparam handles log10 power internally.
with contextlib.redirect_stdout(sys.stderr):
    model = SpectralModel(
        aperiodic_mode=settings["aperiodicMode"],
        peak_width_limits=settings["peakWidthLimits"],
        max_n_peaks=settings["maxPeaks"],
        min_peak_height=settings["minPeakHeight"],
        peak_threshold=settings["peakThreshold"],
        verbose=False,
        debug=True,
    )
    model.fit(freqs, power)
ap = model.results.get_params("aperiodic", version="fit")
periodic = np.atleast_2d(model.results.get_params("periodic", version="fit"))
if settings["aperiodicMode"] == "fixed":
    background = ap[0] - ap[1] * np.log10(freqs)
else:
    background = ap[0] - np.log10(ap[1] + freqs ** ap[2])
peaks = []
for row in periodic:
    if len(row) == 3 and np.all(np.isfinite(row)):
        # Gaussian fit parameters are center, log10 height, standard deviation.
        peaks.append(dict(centerFrequencyHz=float(row[0]), amplitude=float(row[1]),
                          bandwidthHz=float(2.0 * row[2])))
json.dump(dict(version=specparam.__version__, settings=settings, peaks=peaks,
               aperiodicParameters=ap.tolist(), frequencies=freqs.tolist(),
               aperiodicLog10Power=background.tolist(),
               residualLog10Power=(np.log10(power)-background).tolist()),
          sys.stdout, allow_nan=False)
