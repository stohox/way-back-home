"""
生成高质量 44.1 kHz 多变体真实物理建模音效（脚步 / 涉水 / 自由泳划水 / 9mm 手枪 / 双管猎枪）。
使用 numpy 实现带通/低通/共振滤波、瞬态分层、气泡簇、机械滑套与室外多抽头立体声回声尾音。
"""
import os
import wave
import numpy as np

SR = 44100
OUT_DIR = r"D:\devkit\Godot\way-back-home\assets\audio\sfx"


def ensure_dir():
    os.makedirs(OUT_DIR, exist_ok=True)


def write_wav(name, data, stereo=False):
    path = os.path.join(OUT_DIR, name)
    arr = np.clip(data, -1.0, 1.0)
    if stereo:
        assert arr.ndim == 2 and arr.shape[1] == 2
        pcm = (arr * 32767.0).astype(np.int16)
        nch = 2
    else:
        pcm = (arr * 32767.0).astype(np.int16)
        nch = 1
    with wave.open(path, "wb") as wf:
        wf.setnchannels(nch)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
    kb = os.path.getsize(path) / 1024.0
    print(f"wrote {name:28s} {kb:6.1f} KB  ({arr.shape[0]/SR:.2f}s {'ST' if stereo else 'MO'})")


def one_pole_lp(x, cutoff_hz):
    dt = 1.0 / SR
    rc = 1.0 / (2.0 * np.pi * max(20.0, cutoff_hz))
    alpha = dt / (rc + dt)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += alpha * (x[i] - acc)
        y[i] = acc
    return y


def one_pole_hp(x, cutoff_hz):
    return x - one_pole_lp(x, cutoff_hz)


def bp_filter(x, lo_hz, hi_hz):
    return one_pole_hp(one_pole_lp(x, hi_hz), lo_hz)


def fft_bp(x, lo_hz, hi_hz, slope=2.0):
    n = len(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    spec = np.fft.rfft(x)
    # 平滑频域带通
    lo_m = 1.0 / (1.0 + (lo_hz / np.maximum(freqs, 1.0)) ** (2.0 * slope))
    hi_m = 1.0 / (1.0 + (freqs / max(hi_hz, 10.0)) ** (2.0 * slope))
    return np.fft.irfft(spec * lo_m * hi_m, n=n)


def norm_peak(x, target=0.82):
    pk = float(np.max(np.abs(x)))
    return x * (target / pk) if pk > 1e-6 else x


def soft_clip(x, drive=1.4):
    return np.tanh(x * drive) / np.tanh(drive)


def add_stereo_outdoor_echo(mono, tail_sec=1.15, wet=0.45, seed=1):
    """模拟室外乡村/街道多抽头反射 + 空气低通衰减，让枪声有真实空间纵深"""
    rng = np.random.default_rng(seed)
    n_out = len(mono) + int(tail_sec * SR)
    L = np.zeros(n_out, dtype=np.float64)
    R = np.zeros(n_out, dtype=np.float64)
    L[:len(mono)] += mono
    R[:len(mono)] += mono

    # 早期街墙/地面反射（12ms–180ms）+ 远山/建筑漫反射（220ms–980ms）
    taps = [
        (0.017, 0.24, 0.08, 2800),
        (0.034, 0.09, 0.26, 2400),
        (0.068, 0.20, 0.16, 1900),
        (0.115, 0.13, 0.21, 1500),
        (0.185, 0.16, 0.11, 1200),
        (0.285, 0.10, 0.14, 920),
        (0.410, 0.12, 0.08, 760),
        (0.560, 0.07, 0.09, 640),
        (0.740, 0.06, 0.05, 520),
    ]
    for delay_s, gL, gR, lp_hz in taps:
        d = int((delay_s + rng.uniform(-0.004, 0.004)) * SR)
        if d < 0 or d >= n_out:
            continue
        refl = fft_bp(mono, 80.0, lp_hz, slope=1.8)
        end = min(n_out, d + len(refl))
        L[d:end] += refl[:end - d] * gL * wet * 1.4
        R[d:end] += refl[:end - d] * gR * wet * 1.4

    # 宽阔室外散射噪声尾音
    t_tail = np.arange(n_out) / SR
    tail_env = np.exp(-t_tail * (2.9 if tail_sec < 1.3 else 2.05)) * np.clip(t_tail / 0.025, 0.0, 1.0)
    tail_l = fft_bp(rng.standard_normal(n_out), 110.0, 1450.0, 1.6) * tail_env * 0.22 * wet
    tail_r = fft_bp(rng.standard_normal(n_out), 110.0, 1450.0, 1.6) * tail_env * 0.22 * wet
    L += tail_l
    R += tail_r

    st = np.stack([L, R], axis=1)
    # 末尾 40ms 柔和淡出避免咔哒
    fade = min(len(st), int(0.04 * SR))
    st[-fade:] *= np.linspace(1.0, 0.0, fade)[:, None]
    return norm_peak(st, 0.90)


def make_step_dirt(seed):
    rng = np.random.default_rng(seed)
    dur = 0.24
    n = int(dur * SR)
    t = np.arange(n) / SR
    # 温暖真实的土路脚底着地声（低频体重闷响 + 柔和压实泥土摩擦，彻底去掉高频沙沙杂音）
    f_heel = rng.uniform(62.0, 78.0)
    heel = np.sin(2 * np.pi * np.cumsum(f_heel * (1.0 - 0.35 * t / dur)) / SR) * np.exp(-t * 28.0) * 0.85
    body = np.sin(2 * np.pi * rng.uniform(118.0, 145.0) * t) * np.exp(-t * 36.0) * 0.38
    grit_env = np.exp(-t * 22.0) * np.clip(t / 0.008, 0.0, 1.0)
    grit = fft_bp(rng.standard_normal(n), 180.0, 980.0, 2.0) * grit_env * 0.42
    t2 = np.maximum(0.0, t - rng.uniform(0.045, 0.065))
    roll_env = np.where(t > 0.045, np.exp(-t2 * 30.0) * np.clip(t2 / 0.010, 0.0, 1.0), 0.0)
    roll = fft_bp(rng.standard_normal(n), 220.0, 1150.0, 2.0) * roll_env * 0.24
    out = soft_clip(heel + body + grit + roll, 1.15)
    fade = int(0.03 * SR)
    out[-fade:] *= np.linspace(1.0, 0.0, fade)
    return norm_peak(out, 0.44)


def make_step_concrete(seed):
    rng = np.random.default_rng(seed)
    dur = 0.18
    n = int(dur * SR)
    t = np.arange(n) / SR
    # 柔和真实的运动鞋踩水泥路面声（橡胶鞋底弹性闷击 + 适度硬地轻拍，不刺耳不炸麦）
    f_body = rng.uniform(86.0, 108.0)
    thump = np.sin(2 * np.pi * f_body * t) * np.exp(-t * 34.0) * 0.82
    tap = np.sin(2 * np.pi * rng.uniform(210.0, 270.0) * t) * np.exp(-t * 48.0) * 0.42
    sole = fft_bp(rng.standard_normal(n), 320.0, 1650.0, 2.0) * np.exp(-t * 46.0) * np.clip(t / 0.004, 0.0, 1.0) * 0.36
    dt2 = rng.uniform(0.042, 0.058)
    t2 = np.maximum(0.0, t - dt2)
    toe_env = np.where(t > dt2, np.exp(-t2 * 44.0) * np.clip(t2 / 0.005, 0.0, 1.0), 0.0)
    toe = fft_bp(rng.standard_normal(n), 360.0, 1450.0, 2.0) * toe_env * 0.22
    out = soft_clip(thump + tap + sole + toe, 1.1)
    fade = int(0.025 * SR)
    out[-fade:] *= np.linspace(1.0, 0.0, fade)
    return norm_peak(out, 0.42)


def make_step_grass(seed):
    rng = np.random.default_rng(seed)
    dur = 0.25
    n = int(dur * SR)
    t = np.arange(n) / SR
    # 松软泥地低频 + 柔润草叶轻拂（抑制 3kHz 以上刺耳白噪）
    thud = np.sin(2 * np.pi * rng.uniform(56.0, 70.0) * t) * np.exp(-t * 24.0) * 0.65
    env1 = np.sin(np.pi * np.clip(t / 0.16, 0.0, 1.0)) ** 1.5
    brush = fft_bp(rng.standard_normal(n), 420.0, 1850.0, 2.0) * env1 * 0.34
    soft_air = fft_bp(rng.standard_normal(n), 180.0, 680.0, 2.0) * np.exp(-t * 15.0) * 0.36
    out = thud + brush + soft_air
    fade = int(0.035 * SR)
    out[-fade:] *= np.linspace(1.0, 0.0, fade)
    return norm_peak(out, 0.38)


def add_bubbles(buf, rng, count, t_lo, t_hi, f_lo=260.0, f_hi=1050.0, amp=0.18):
    n = len(buf)
    for _ in range(count):
        start = int(rng.uniform(t_lo, t_hi) * SR)
        bdur = rng.uniform(0.018, 0.055)
        blen = min(n - start, int(bdur * SR))
        if blen <= 8:
            continue
        bt = np.arange(blen) / SR
        f0 = rng.uniform(f_lo, f_hi)
        # 真实水泡特征：频率指数上扬（Minnaert 共振气泡收缩效应）！
        freq = f0 * (1.0 + 1.15 * (bt / bdur))
        env = np.sin(np.pi * bt / bdur) ** 1.3 * np.exp(-bt * 18.0)
        buf[start:start+blen] += np.sin(2 * np.pi * np.cumsum(freq) / SR) * env * rng.uniform(amp * 0.5, amp)


def make_step_water(seed):
    """浅水涉水脚步（真实入水拍打 + 搅水湍流 + 上扬共振气泡簇）"""
    rng = np.random.default_rng(seed)
    dur = 0.44
    n = int(dur * SR)
    t = np.arange(n) / SR
    slap = fft_bp(rng.standard_normal(n), 320.0, 5200.0, 1.3) * np.exp(-t * 16.0) * np.clip(t / 0.008, 0.0, 1.0) * 0.72
    churn = fft_bp(rng.standard_normal(n), 180.0, 1650.0, 1.5) * np.exp(-t * 7.8) * np.clip(t / 0.025, 0.0, 1.0) * 0.62
    bubbles = np.zeros(n)
    add_bubbles(bubbles, rng, rng.integers(5, 10), 0.02, 0.34, 240.0, 920.0, 0.22)
    out = slap + churn + bubbles
    fade = int(0.04 * SR)
    out[-fade:] *= np.linspace(1.0, 0.0, fade)
    return norm_peak(out, 0.58)


def make_swim_stroke(seed):
    """自由泳完整一次划水（立体声：入水拍溅 → 水下厚重抱水推涌 → 尾流气泡群）"""
    rng = np.random.default_rng(seed)
    dur = 0.76
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros((n, 2), dtype=np.float64)
    side = -1.0 if (seed % 2 == 0) else 1.0

    for ch in range(2):
        pan_gain = 1.0 if (ch == (0 if side < 0 else 1)) else 0.72
        # 1) 手臂入水清脆拍击
        entry_env = np.exp(-t * 20.0) * np.clip(t / 0.010, 0.0, 1.0)
        entry = fft_bp(rng.standard_normal(n), 420.0, 6200.0, 1.3) * entry_env * 0.68
        # 2) 水下浑厚抱水划动涌流（频率从高到低平滑掠过）
        pull_env = np.sin(np.pi * np.clip((t - 0.04) / 0.58, 0.0, 1.0)) ** 1.35
        pull_mid = fft_bp(rng.standard_normal(n), 150.0, 1100.0, 1.5) * pull_env * 0.85
        pull_sub = fft_bp(rng.standard_normal(n), 60.0, 320.0, 1.8) * pull_env * 0.45
        # 3) 尾流连续飞溅与水泡群
        spray_env = np.exp(-np.maximum(0.0, t - 0.12) * 5.2) * np.clip((t - 0.06) / 0.08, 0.0, 1.0)
        spray = fft_bp(rng.standard_normal(n), 1400.0, 7200.0, 1.3) * spray_env * 0.34
        bub = np.zeros(n)
        add_bubbles(bub, rng, rng.integers(8, 14), 0.04, 0.62, 190.0, 880.0, 0.24)
        out[:, ch] = (entry + pull_mid + pull_sub + spray + bub) * pan_gain

    fade = int(0.08 * SR)
    out[-fade:] *= np.linspace(1.0, 0.0, fade)[:, None]
    return norm_peak(out, 0.68)


def make_pistol_9mm(seed):
    """写实室外 9mm 手枪（超音速裂响 + 胸腔低频冲击 + 金属滑套咔哒 + 1.1s 室外立体声反射回声）"""
    rng = np.random.default_rng(seed)
    dry_dur = 0.24
    n = int(dry_dur * SR)
    t = np.arange(n) / SR
    # 1) 极短锐利爆裂瞬态（0–7ms）
    crack = fft_bp(rng.standard_normal(n), 900.0, 14000.0, 1.2) * np.exp(-t * 145.0) * 1.35
    # 2) 膛压胸腔冲击波（165Hz → 48Hz 急速下潜）
    f_p = 48.0 + 145.0 * np.exp(-t * 42.0)
    boom = np.sin(2 * np.pi * np.cumsum(f_p) / SR) * np.exp(-t * 28.0) * 1.10
    # 3) 中频爆燃撕裂体量
    body = fft_bp(rng.standard_normal(n), 220.0, 4400.0, 1.4) * np.exp(-t * 32.0) * 0.92
    # 4) 36ms 金属套筒复进咔哒
    t_s = np.maximum(0.0, t - 0.036)
    slide = np.where(t > 0.036, np.sin(2 * np.pi * rng.uniform(1850.0, 2150.0) * t_s) * np.exp(-t_s * 110.0) * 0.24, 0.0)
    dry = soft_clip(crack + boom + body + slide, 2.1)
    return add_stereo_outdoor_echo(dry, tail_sec=1.05, wet=0.52, seed=seed + 100)


def make_shotgun(seed):
    """写实室外 12 号双管猎枪（重型爆轰 + 强劲超低频推力 + 金属弹壳余响 + 1.55s 河谷滚雷回声）"""
    rng = np.random.default_rng(seed)
    dry_dur = 0.36
    n = int(dry_dur * SR)
    t = np.arange(n) / SR
    # 1) 巨响宽频撕裂爆点
    crack = fft_bp(rng.standard_normal(n), 450.0, 12500.0, 1.1) * np.exp(-t * 68.0) * 1.55
    # 2) 重型胸口炮击感（120Hz → 34Hz）
    f_b = 34.0 + 96.0 * np.exp(-t * 22.0)
    boom = np.sin(2 * np.pi * np.cumsum(f_b) / SR) * np.exp(-t * 14.5) * 1.42
    # 3) 厚实火药爆燃咆哮
    roar = fft_bp(rng.standard_normal(n), 110.0, 3200.0, 1.3) * np.exp(-t * 15.0) * 1.15
    # 4) 轻微木托/金属回震
    t_s = np.maximum(0.0, t - 0.065)
    clack = np.where(t > 0.065, np.sin(2 * np.pi * 620.0 * t_s) * np.exp(-t_s * 65.0) * 0.16, 0.0)
    dry = soft_clip(crack + boom + roar + clack, 2.4)
    return add_stereo_outdoor_echo(dry, tail_sec=1.55, wet=0.68, seed=seed + 200)


def main():
    ensure_dir()
    for i in range(1, 5):
        write_wav(f"sfx_step_dirt_{i:02d}.wav", make_step_dirt(100 + i), stereo=False)
        write_wav(f"sfx_step_concrete_{i:02d}.wav", make_step_concrete(200 + i), stereo=False)
        write_wav(f"sfx_step_grass_{i:02d}.wav", make_step_grass(300 + i), stereo=False)
        write_wav(f"sfx_step_water_{i:02d}.wav", make_step_water(400 + i), stereo=False)
        write_wav(f"sfx_swim_stroke_{i:02d}.wav", make_swim_stroke(500 + i), stereo=True)
    for i in range(1, 4):
        write_wav(f"sfx_pistol_9mm_{i:02d}.wav", make_pistol_9mm(600 + i), stereo=True)
        write_wav(f"sfx_shotgun_{i:02d}.wav", make_shotgun(700 + i), stereo=True)
    print("Done generating realistic 44.1 kHz SFX pack!")


if __name__ == "__main__":
    main()
