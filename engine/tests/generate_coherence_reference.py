"""Regenerate independent numerical fixtures; requires NumPy and SciPy.

Run from any directory. Does not import or execute BrainStory implementation.
Chronux's positive-frequency PSD convention is intentionally not doubled.
"""
import json
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfiltfilt, detrend
from scipy.signal.windows import dpss

fs = 128.0
n = 1536
t = np.arange(n) / fs
channels = np.array([
    np.sin(2*np.pi*10*t)+0.3*np.cos(2*np.pi*21*t)+0.08*np.sin(2*np.pi*3.1*t),
    0.7*np.sin(2*np.pi*10*t+0.8)+0.4*np.sin(2*np.pi*17.2*t),
    0.2*np.cos(2*np.pi*10*t)+0.5*np.sin(2*np.pi*8.3*t),
])
sos = butter(3, [1, 50], btype='bandpass', fs=fs, output='sos')
filtered = sosfiltfilt(sos, channels, padlen=18)
processed = detrend(filtered, axis=1)
win = 384
tapers = dpss(win, 3.0, Kmax=5, sym=True, norm=2)
matrices = np.zeros((151,3,3), dtype=complex)
for start in range(0,n-win+1,win):
    for taper in tapers:
        x = np.fft.rfft(processed[:,start:start+win]*taper,axis=1)[:,:151]
        matrices += np.einsum('if,jf->fij',x,x.conj())/(fs*20)
# Compact fixture at selected frequencies, including complex off-diagonals.
refs=[]
for i in [0,6,25,30,51,63,150]:
    vals, vecs = np.linalg.eigh(matrices[i])
    refs.append(dict(index=i, matrix=np.stack([matrices[i].real,matrices[i].imag],axis=-1).reshape(-1,2).tolist(),
                     eigenvalues=vals[::-1].tolist(), coherentPower=(vals[-1]*np.abs(vecs[:,-1])**2).tolist()))
fixture=dict(recording=dict(channelLabels=['C3','C4','Cz'],channels=channels.tolist(),sampleRate=fs),
             config=dict(channelLabels=['C3','C4','Cz'],reference=dict(kind='none')),
             reference=refs,
             filterInput=channels[0].tolist(),filterExpected=filtered[0].tolist(),
             tapers=tapers[:,:8].tolist())
path=Path(__file__).parent/'fixtures'/'coherence_scipy.json'
path.write_text(json.dumps(fixture,separators=(',',':'))+'\n')
print(path)
