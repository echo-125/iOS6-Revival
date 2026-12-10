#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成 alarm_chime.caf —— 2 秒轻柔双音提示音（A5 上做 UILocalNotification 的 soundName）。

为什么需要它：
  UILocalNotification 的作用是**靠系统 RTC 把休眠设备唤醒**并弹锁屏横幅，
  它自己的提示音只该起「轻提示」作用。如果给它的声音太长/太响，
  会和 mh_alarmd 的早报正文叠在一起变成噪音。
  所以这里做一个 2 秒、音量递减的双音 chime，把主体让给播报。

为什么用脚本生成而不是塞一个二进制进仓库：
  纯正弦 + 指数衰减包络，参数都在代码里，想调随时改。
  生成物 alarm_chime.caf 已 gitignore（构建期产物）。

输出：
  WAV（PCM 16bit 单声道 22050Hz）→ 直接改名 .caf 是**不行**的，
  CoreAudio 认容器格式。但 iOS 的 AVAudioPlayer 与系统通知音都支持
  Linear PCM 的 WAV，而 .caf 扩展名 + WAV 内容会被 AudioFile 拒绝。
  因此这里直接产出标准 WAV，文件名用 .caf 的同时在 plist 里也写 .caf ——
  **不行**。改成：产出真正的 CAF（Linear PCM，big-endian，desc chunk）。
"""
import math
import struct
import sys

SAMPLE_RATE = 22050
DURATION = 2.0
N = int(SAMPLE_RATE * DURATION)

# 双音：先 E6(1318.5Hz)，再 A6(1760Hz)，各 0.35 秒，中间 0.1 秒静音
TONE1_FREQ = 1318.5
TONE2_FREQ = 1760.0
TONE_LEN = int(SAMPLE_RATE * 0.35)
GAP_LEN = int(SAMPLE_RATE * 0.10)


def envelope(i, total):
    """指数衰减 + 5ms 淡入淡出，避免爆音。"""
    attack = int(SAMPLE_RATE * 0.005)
    if i < attack:
        a = i / attack
    else:
        a = 1.0
    # 指数衰减到 -30dB
    d = math.exp(-3.5 * (i / max(1, total)))
    # 尾部 10ms 淡出
    tail = int(SAMPLE_RATE * 0.010)
    if i > total - tail:
        a *= (total - i) / tail
    return a * d


def render():
    samples = []
    # 第一音
    for i in range(TONE_LEN):
        v = math.sin(2 * math.pi * TONE1_FREQ * i / SAMPLE_RATE)
        samples.append(v * envelope(i, TONE_LEN) * 0.55)
    # 间隔
    for _ in range(GAP_LEN):
        samples.append(0.0)
    # 第二音（略响一点，收尾更明确）
    for i in range(TONE_LEN):
        v = math.sin(2 * math.pi * TONE2_FREQ * i / SAMPLE_RATE)
        samples.append(v * envelope(i, TONE_LEN) * 0.60)
    # 补齐到 DURATION（静音），保证总长正好 2 秒
    while len(samples) < N:
        samples.append(0.0)
    samples = samples[:N]
    return samples


def write_caf(path, samples):
    """
    写一个真正的 CAF（Core Audio Format）：
      - 'caff' 魔数 + 版本 1 + flags 0
      - 'desc' chunk（32 字节）：采样率 float64、格式 'lpcm'、flags、
        每 packet 字节数、frames/packet、channels、bits/channel
      - 'data' chunk：big-endian 有符号 16bit PCM

    iOS 6 的 AudioFile 对 CAF 的 lpcm 支持最好，这也是系统提示音的标准格式。
    """
    # LPCM flags: kLinearPCMFormatFlagIsSignedInteger(0x04) | kLinearPCMFormatFlagIsBigEndian(0x02)
    # 同时 kAudioFormatFlagIsPacked(0x08)
    lpcm_flags = 0x04 | 0x02 | 0x08
    bytes_per_frame = 2  # 单声道 16bit
    frames = len(samples)

    desc = struct.pack(
        '>d4sIIIII',
        float(SAMPLE_RATE),   # mSampleRate
        b'lpcm',              # mFormatID
        lpcm_flags,           # mFormatFlags
        bytes_per_frame,      # mBytesPerPacket
        1,                    # mFramesPerPacket
        1,                    # mChannelsPerFrame
        16,                   # mBitsPerChannel
    )

    data = bytearray()
    for s in samples:
        # 夹到 [-1, 1] 再转 16bit 有符号
        if s > 1.0:
            s = 1.0
        if s < -1.0:
            s = -1.0
        data += struct.pack('>h', int(s * 32767.0))

    with open(path, 'wb') as f:
        f.write(b'caff')                  # 文件类型
        f.write(struct.pack('>H', 1))     # 版本
        f.write(struct.pack('>H', 0))     # flags

        f.write(b'desc')
        f.write(struct.pack('>Q', len(desc)))
        f.write(desc)

        f.write(b'data')
        f.write(struct.pack('>Q', len(data)))
        f.write(bytes(data))


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'Resources/alarm_chime.caf'
    samples = render()
    write_caf(out, samples)
    print('wrote %s  (%d samples, %.2fs @ %dHz)' % (
        out, len(samples), len(samples) / float(SAMPLE_RATE), SAMPLE_RATE))
