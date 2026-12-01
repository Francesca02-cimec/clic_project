# -*- coding: utf-8 -*-
"""
Stacks data_*.csv + trajectories_*.csv of all sessions/participants (as the
MATLAB script does) and makes the figures of the plotting module.

A window opens so you can choose the data_*.csv files (Ctrl/Shift for several).
The matching trajectories_*.csv must be in the same folder as each data file.

Put this file in the same folder as figures_and_analysis.py and run it.
"""
import glob
import os
import sys
import types
import importlib
from tkinter import Tk, filedialog
import numpy as np
import pandas as pd

# ---- SETTINGS --------------------------------------------------------------
# Folder where the file-choosing window starts (you can still browse anywhere)
DATA_DIR = r"C:\Users\franc\OneDrive\Desktop\barcellona\code\results - auditory discrimination task"
PLOT_MODULE = 'figures_and_analysis'      # name of the file with the plotting code (no .py)
OUT_NAME = 'all_participants.csv'  # only used to name the png files
N_CLICKS = 8
# Time of each click from stimulus onset (ms). The csv only has the sequence,
# so set the real onset / interval of your task here. They only affect the
# click-time labels and dashed lines of the regression-weight figures.
CLICK_T0_MS = 0.0
CLICK_DT_MS = 50.0
# ----------------------------------------------------------------------------

# make sure Python looks for the plotting module in the same folder as this file
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# the plotting module imports src.n_readouts (not needed here): stub it
try:
    import src.n_readouts  # noqa: F401
except Exception:
    src = types.ModuleType('src')
    nr = types.ModuleType('src.n_readouts')
    nr.COM_BOUND0 = 0
    src.n_readouts = nr
    sys.modules['src'], sys.modules['src.n_readouts'] = src, nr

pf = importlib.import_module(PLOT_MODULE)


def choose_files():
    root = Tk()
    root.withdraw()
    root.attributes('-topmost', True)   # makes the window appear in front
    files = filedialog.askopenfilenames(
        title='Select the data_*.csv file(s)',
        initialdir=DATA_DIR if os.path.isdir(DATA_DIR) else os.getcwd(),
        filetypes=[('data CSV files', 'data_*.csv'), ('All CSV files', '*.csv')])
    root.destroy()
    return sorted(files)


def load_all(d_files):
    if not d_files:
        raise FileNotFoundError('No files selected')
    D, T = [], []
    for s, f in enumerate(d_files, start=1):
        tf = os.path.join(os.path.dirname(f),
                          os.path.basename(f).replace('data_', 'trajectories_', 1))
        if not os.path.exists(tf):
            raise FileNotFoundError('No trajectory file for ' + f)
        ds, ts = pd.read_csv(f), pd.read_csv(tf)
        ds['session'], ts['session'] = s, s
        print('Session %d: %s (%d trials, %d samples)' % (s, os.path.basename(f), len(ds), len(ts)))
        D.append(ds)
        T.append(ts)
    d, t = pd.concat(D, ignore_index=True), pd.concat(T, ignore_index=True)
    # trial numbers restart in every file -> unique key
    d['key'] = d.session*100000 + d.trial
    t['key'] = t.session*100000 + t.trial
    return d, t


def build_d(d, t):
    v = d[(d.valid == 1) & (d.status == 'ok')]
    print('Valid trials: %d of %d' % (len(v), len(d)))
    groups = dict(list(t.sort_values(['key', 'time_s']).groupby('key')))

    keep, traj, traj_y, t_mov, stim_cols = [], [], [], [], []
    for _, r in v.iterrows():
        g = groups.get(r.key)
        if g is None or len(g) < 5:
            continue
        tt = (g.time_s.values - g.time_s.values[0])*1e3          # ms from onset
        if tt[-1] <= 0:
            continue
        # the plotting code assumes 1 sample = 1 ms: resample
        grid = np.arange(0, np.floor(tt[-1]) + 1)
        x = np.interp(grid, tt, g.x_pix.values - g.x_pix.values[0])
        y = np.interp(grid, tt, g.y_pix.values - g.y_pix.values[0])
        seq = str(r.click_seq)
        # python convention: right = +1, left = -1 (MATLAB used L = +1)
        stim_cols.append([1 if c == 'R' else -1 for c in seq])
        traj.append(x)
        traj_y.append(y)
        t_mov.append(g.time_s.values[0]*1e3)
        keep.append(r)
    v = pd.DataFrame(keep)
    stim = np.array(stim_cols, dtype=float).T                      # clicks x trials
    resp_fin = np.where(v.response.values == 'right', 1, -1)
    print('Trials with usable trajectories: %d' % len(v))

    return dict(
        trial=v.key.values.astype(int),
        n_right=(stim > 0).sum(0), n_left=(stim < 0).sum(0),
        resp_first=resp_fin, resp_fin=resp_fin,
        n_com=np.zeros(len(v), dtype=int),
        mt=np.array([len(x) for x in traj]),
        x_val_at_updt=np.zeros(len(v)),
        traj=traj, traj_y=traj_y, t_mov_ms=np.array(t_mov),
        stim=stim,
        t_stim_ms=CLICK_T0_MS + CLICK_DT_MS*np.arange(stim.shape[0]),
        params={}, coms=None)


if __name__ == '__main__':
    files = choose_files()
    if not files:
        sys.exit('No files selected.')
    # short folder outside OneDrive/Desktop (avoids long-path and sync problems)
    OUT_DIR = os.path.join(os.path.expanduser('~'), 'figures_python')
    os.makedirs(OUT_DIR, exist_ok=True)
    data, traj = load_all(files)
    dd = build_d(data, traj)
    # (the evidence / change-of-mind figure needs model output, so it is skipped)
    paths = [
        pf._Avg_traj_vs_time(dd, OUT_NAME, OUT_DIR),
        pf._AvgX_vs_AvgY_traj(dd, OUT_NAME, OUT_DIR),
        pf._Linear_regression_click_vs_time(dd, OUT_NAME, OUT_DIR, 'x'),
        pf._embeded_click_weights_regression_vs_time(dd, OUT_NAME, OUT_DIR, 'x'),
        pf._Linear_regression_click_vs_time(dd, OUT_NAME, OUT_DIR, 'y'),
        pf._embeded_click_weights_regression_vs_time(dd, OUT_NAME, OUT_DIR, 'y'),
        pf._Logistic_regression_click_vs_choice(dd, OUT_NAME, OUT_DIR),
        pf._Difference_clicks_vs_MT(dd, OUT_NAME, OUT_DIR),
    ]
    print('\n'.join(p for p in paths if p))