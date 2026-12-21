"""
Plays the audio that FPGA 2 sends over the CP2102 USB-to-serial adapter.

FPGA 2 sends 24414 samples per second, 14 bits each, as 2 bytes:
    byte 1 = 1 s13..s7   (top bit 1 marks the start of a sample)
    byte 2 = 0 s6..s0
at 921600 baud. This script reads them, turns up the volume, converts the
rate to 48000 Hz and plays it on the laptop speakers. Once a second it prints
how many samples arrived and a loudness bar.

Install once:   pip install pyserial sounddevice numpy
Run:            python fpga_audio_player.py
Options:        --port COM5   pick the port by hand (otherwise the CP210x is found)
                --gain 1      volume (1 = as sent; try 0.5 to 8)
                --gate 0.02   noise gate: quieter than this is muted (0 = off)
                --lowcut 150  removes hum and rumble below this many Hz (0 = off)
                --out jack    where to play: "jack" = the laptop's headphone jack
                              (Genius speakers or wired headphones), "laptop" =
                              the laptop's own speakers, or a number from --list
                --wav out.wav also save what you hear to a WAV file
                --echo 1.5    echo suppressor strictness (higher = mutes more, try 1.2 to 8)
                --noecho      turn off the echo suppressor
                --noguard     turn off the howl guard
                --list        show the serial ports and audio outputs, then exit
While it runs, press:
    J  play on the jack (Genius speakers or headphones)
    L  play on the laptop's own speakers
    +  louder      -  quieter      C  measure the echo again      Q  quit
Echo suppressor: at start it plays two short beeps and measures how long the
echo takes to come back and how loud it is. After that, sound that is only
the echo of what was just played is muted at once, so it cannot build up.
Stay quiet during the beeps. Press C to measure again (for example after
moving the speaker or changing its volume knob). Headphones need none of this.
If the CP2102 drops out (for example when a cable is plugged in), the script
waits and reconnects by itself.
"""
import argparse
import sys
import threading
import time
import wave

try:
    import msvcrt                       # key presses on Windows
except ImportError:
    msvcrt = None

import numpy as np
import serial
import serial.tools.list_ports
import sounddevice as sd

BAUD = 921600
FS_IN = 50_000_000 / 1024 / 2          # 24414.0625 samples per second
FS_OUT = 48000
TARGET = int(0.08 * FS_IN)             # keep about 80 ms in the buffer


def find_port():
    ports = list(serial.tools.list_ports.comports())
    for p in ports:
        text = f"{p.description} {p.manufacturer or ''}"
        if "CP210" in text or "Silicon Labs" in text:
            return p.device
    if len(ports) == 1:
        return ports[0].device
    return None


def find_output(choice):
    """Turns "jack", "laptop" or a number into an audio output number."""
    if choice is None:
        return None
    if str(choice).isdigit():
        return int(choice)
    want = "Headphones" if choice == "jack" else "Speakers"
    devs = sd.query_devices()
    apis = sd.query_hostapis()
    best = None
    for i, d in enumerate(devs):
        if d["max_output_channels"] < 1 or want not in d["name"] or "Realtek" not in d["name"]:
            continue
        api = apis[d["hostapi"]]["name"]
        if "MME" in api:                   # the most forgiving Windows audio system
            return i
        if best is None:
            best = i
    return best


def open_serial(port_arg):
    port = port_arg or find_port()
    if not port:
        return None, None
    try:
        ser = serial.Serial(port, BAUD, timeout=0.05)
        ser.reset_input_buffer()
        return ser, port
    except (serial.SerialException, OSError):
        return None, port


class Parser:
    """Turns the byte stream into samples (-1.0 .. +1.0)."""

    def __init__(self):
        self.left = b""

    def feed(self, data):
        buf = self.left + data
        if len(buf) < 2:
            self.left = buf
            return np.zeros(0, np.float32)
        a = np.frombuffer(buf, np.uint8)
        start = (a[:-1] & 0x80) != 0
        second = (a[1:] & 0x80) == 0
        idx = np.nonzero(start & second)[0]
        v = ((a[idx].astype(np.int32) & 0x7F) << 7) | (a[idx + 1] & 0x7F)
        v = np.where(v >= 8192, v - 16384, v)
        self.left = buf[-1:] if (a[-1] & 0x80) else b""
        return (v / 8192.0).astype(np.float32)


class Cleaner:
    """Low-cut filter and noise gate, applied to the samples as they arrive.

    The low-cut filter (first order) removes the mic's DC offset, hum and
    rumble. The gate mutes the output when nobody is speaking, so the room
    noise is not played, and the speaker cannot keep feeding itself back into
    the mic between words. It opens in a few ms and closes after 250 ms of quiet.
    """

    def __init__(self, gate, lowcut):
        self.gate = gate
        self.a = np.exp(-2 * np.pi * lowcut / FS_IN) if lowcut > 0 else None
        self.x1 = 0.0
        self.y1 = 0.0
        self.env = 0.0
        self.g = 0.0
        self.hold = 0
        self.blk = 128

    def process(self, x):
        if self.a is not None:                        # y[n] = a*(y[n-1] + x[n] - x[n-1])
            y = np.empty_like(x)
            x1, y1, a = self.x1, self.y1, self.a
            for i in range(len(x)):
                y1 = a * (y1 + x[i] - x1)
                x1 = x[i]
                y[i] = y1
            self.x1, self.y1 = x1, y1
            x = y
        if self.gate <= 0:
            return x
        out = np.empty_like(x)
        hold_blocks = int(0.35 * FS_IN / self.blk)
        for s0 in range(0, len(x), self.blk):
            seg = x[s0:s0 + self.blk]
            level = float(np.sqrt(np.mean(seg * seg))) if len(seg) else 0.0
            self.env = max(level, self.env * 0.9)
            if self.env > self.gate:
                self.hold = hold_blocks
            elif self.hold > 0:
                self.hold -= 1
            target = 1.0 if self.hold > 0 else 0.0
            g0 = self.g
            self.g = g0 + (target - g0) * (0.5 if target > g0 else 0.05)
            out[s0:s0 + self.blk] = seg * np.linspace(g0, self.g, len(seg), dtype=np.float32)
        return out


class EchoSuppressor:
    """Mutes the echo of what the speaker just played, before it can loop.

    At start (and when you press C) it plays two short beeps and measures how
    long the sound takes to come back through the mic and the FPGA link (the
    loop delay) and how loud it comes back (the coupling). From then on, for
    every 10 ms of incoming sound it works out how much echo to expect from
    what was played one loop delay earlier. If the incoming sound is not
    clearly louder than that (margin, default 1.5x in energy), it is echo
    and is turned down 26 dB, so it cannot build up. When your voice is
    heard, the sound stays open a little longer (up to 120 ms, always well
    under the echo delay) so the ends of words are not cut off.
    """

    BLK = 256                                         # 10.5 ms at 24414 Hz

    def __init__(self, margin=4.0, on=True):
        self.on = on
        self.margin = margin
        self.lag = None                               # loop delay in blocks
        self.c = 0.0                                  # echo energy / played energy
        self.jit = 6                                  # +/- 63 ms for delay wobble
        self.out_e = [0.0] * 200                      # played energy per block, last 2 s
        self.acc = np.zeros(0, np.float32)
        self.g = 1.0
        self.blocked = 0
        self.floor = 0.05                             # echo is turned down 26 dB, not cut dead
        self.hang = 0                                 # blocks left of "still talking"
        self.voice_e = 0.0
        # calibration state
        self.cal = None

    # ---------- calibration ----------
    def start_calibration(self):
        n = self.BLK
        tone = (0.3 * np.sin(2 * np.pi * 1000 * np.arange(int(0.15 * FS_IN)) / FS_IN)).astype(np.float32)
        quiet = np.zeros(int(0.45 * FS_IN), np.float32)
        sig = np.concatenate((quiet, tone, quiet, tone, quiet, quiet))
        sig = sig[:len(sig) // n * n]
        self.cal = {"sig": sig, "pos": 0, "out": [], "inp": []}

    def calibrating(self):
        return self.cal is not None

    def cal_feed(self, x):
        """During calibration: returns beep samples to play in place of x."""
        c = self.cal
        out = c["sig"][c["pos"]:c["pos"] + len(x)]
        if len(out) < len(x):
            out = np.concatenate((out, np.zeros(len(x) - len(out), np.float32)))
        c["pos"] += len(x)
        self._blocks(out, c["out"])
        self._blocks(x, c["inp"])
        if c["pos"] >= len(c["sig"]) + int(0.8 * FS_IN):
            self._finish_cal()
        return out

    def _blocks(self, x, lst):
        key = "_acc" + str(id(lst))
        buf = np.concatenate((getattr(self, key, np.zeros(0, np.float32)), x))
        while len(buf) >= self.BLK:
            lst.append(float(np.mean(buf[:self.BLK] ** 2)))
            buf = buf[self.BLK:]
        setattr(self, key, buf)

    def _finish_cal(self):
        o = np.array(self.cal["out"])
        i = np.array(self.cal["inp"])
        n = min(len(o), len(i))
        o, i = o[:n], i[:n]
        noise = np.median(i)
        best, best_lag = 0.0, None
        for lag in range(3, min(60, n - 1)):          # 30 to 630 ms
            score = float(np.dot(o[:n - lag], i[lag:]))
            if score > best:
                best, best_lag = score, lag
        self.cal = None
        if best_lag is None or best <= 0:
            print("Calibration: no echo found (speaker far away or muted). Echo suppressor idle.")
            self.lag, self.c = None, 0.0
            return
        # coupling: all the echo energy that comes back within the delay window,
        # so a delay that wobbles a little does not make the echo look quieter
        beep = o > 0.01
        idx = np.nonzero(beep)[0]
        got = 0.0
        mask = np.zeros(n, bool)
        for k in idx:
            mask[max(0, k + best_lag - self.jit):min(n, k + best_lag + self.jit + 1)] = True
        got = float(np.sum(np.maximum(i[mask] - noise, 0)))
        self.lag = best_lag
        self.c = got / float(np.sum(o[beep]))
        self.hang_blocks = max(2, min(int(0.12 * FS_IN / self.BLK), int(0.45 * best_lag)))
        # stronger echo path, deeper cut, so one trip round the loop always loses at least 26 dB
        self.floor = min(0.05, 0.05 / np.sqrt(max(self.c, 1e-9)))
        print(f"Calibration: echo comes back after {best_lag * self.BLK / FS_IN * 1000:.0f} ms "
              f"at {10 * np.log10(max(self.c, 1e-9)):.1f} dB. Echo suppressor on.")

    # ---------- normal running ----------
    def process(self, x, gain):
        """x: incoming samples (before volume). Returns x with echo muted."""
        if not self.on or self.lag is None or self.c <= 0:
            self._record(x * gain)
            return x
        buf = np.concatenate((self.acc, x))
        out = []
        while len(buf) >= self.BLK:
            b = buf[:self.BLK]
            buf = buf[self.BLK:]
            e_in = float(np.mean(b * b))
            lo = max(0, len(self.out_e) - self.lag - self.jit)
            hi = max(lo + 1, len(self.out_e) - self.lag + self.jit)
            expect = self.c * max(self.out_e[lo:hi])
            if e_in >= self.margin * expect:
                self.hang = self.hang_blocks           # voice: keep the word ending too
                self.voice_e = e_in
            elif self.hang > 0:
                self.hang -= 1
                if self.margin * expect > 0.25 * self.voice_e:
                    self.hang = 0                      # the echo is arriving: close now
            target = 1.0 if self.hang > 0 else self.floor
            g0 = self.g
            # open quickly, close over about 20 ms
            self.g = g0 + (target - g0) * (0.6 if target > g0 else 0.5)
            if target < 1.0:
                self.blocked += 1
            y = b * np.linspace(g0, self.g, self.BLK, dtype=np.float32)
            out.append(y)
            self.out_e.append(float(np.mean((y * gain) ** 2)))
            self.out_e = self.out_e[-200:]
        self.acc = buf
        return np.concatenate(out) if out else np.zeros(0, np.float32)

    def _record(self, y):
        buf = np.concatenate((self.acc, y))
        while len(buf) >= self.BLK:
            self.out_e.append(float(np.mean(buf[:self.BLK] ** 2)))
            buf = buf[self.BLK:]
        self.out_e = self.out_e[-200:]
        self.acc = np.zeros(0, np.float32) if len(buf) == 0 else buf


class FeedbackGuard:
    """Last line of defence: if a loud sound goes on for over 1.2 s with no
    pause at all (a howl), mute 0.8 s and cut the volume to a third."""

    def __init__(self, player, on=True):
        self.player = player
        self.on = on
        self.user_gain = player.gain
        self.blk = 1024
        self.acc = np.zeros(0, np.float32)
        self.run = 0
        self.mute_left = 0
        self.calm = 0
        self.events = 0

    def process(self, x):
        if not self.on:
            return x
        out = x.copy()
        if self.mute_left > 0:
            n = min(self.mute_left, len(out))
            out[:n] = 0
            self.mute_left -= n
        self.acc = np.concatenate((self.acc, x * self.player.gain))
        while len(self.acc) >= self.blk:
            b = self.acc[:self.blk]
            self.acc = self.acc[self.blk:]
            lvl = float(np.sqrt(np.mean(b * b)))
            self.run = self.run + 1 if lvl > 0.12 else 0
            self.calm += 1
            if self.run * self.blk / FS_IN >= 1.2:
                self.player.gain = max(0.02, self.player.gain * 0.35)
                self.mute_left = int(0.8 * FS_IN)
                out[:] = 0
                self.run = 0
                self.calm = 0
                self.events += 1
                print(f"  howl stopped: muted 0.8 s, volume cut to {self.player.gain:.2f}")
            if self.calm * self.blk / FS_IN > 20 and self.player.gain < self.user_gain:
                self.player.gain = min(self.user_gain, self.player.gain * 1.1)
                self.calm = int(16 * FS_IN / self.blk)
        return out


class Player:
    def __init__(self, gain):
        self.gain = gain
        self.buf = np.zeros(0, np.float32)
        self.pos = 0.0
        self.started = False
        self.lock = threading.Lock()
        self.step = FS_IN / FS_OUT
        self.underruns = 0

    def push(self, x):
        with self.lock:
            self.buf = np.concatenate((self.buf, x))
            if len(self.buf) > 3 * TARGET:            # laptop fell behind: drop the oldest
                self.buf = self.buf[-TARGET:]
                self.pos = 0.0

    def callback(self, outdata, frames, time_info, status):
        with self.lock:
            need = int(self.pos + self.step * frames) + 2
            if not self.started:
                if len(self.buf) >= TARGET:
                    self.started = True
                else:
                    outdata[:] = 0
                    return
            if len(self.buf) < need:                  # ran dry: wait for a new cushion
                self.started = False
                self.underruns += 1
                outdata[:] = 0
                return
            t = self.pos + self.step * np.arange(frames)
            seg = self.buf[:need]
            y = np.interp(t, np.arange(len(seg)), seg) * self.gain
            outdata[:, 0] = np.clip(y, -1.0, 1.0)
            adv = self.pos + self.step * frames
            drop = int(adv)
            self.pos = adv - drop
            self.buf = self.buf[drop:]


def main():
    ap = argparse.ArgumentParser(description="Play FPGA 2 audio from the CP2102")
    ap.add_argument("--port")
    ap.add_argument("--gain", type=float, default=1.0)
    ap.add_argument("--gate", type=float, default=0.02)
    ap.add_argument("--lowcut", type=float, default=150.0)
    ap.add_argument("--out", default="jack")
    ap.add_argument("--noguard", action="store_true", help="turn the feedback guard off")
    ap.add_argument("--echo", type=float, default=1.5,
                    help="echo suppressor margin (higher = stricter, mutes more)")
    ap.add_argument("--noecho", action="store_true", help="turn the echo suppressor off")
    ap.add_argument("--wav")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list:
        print("Serial ports:")
        for p in serial.tools.list_ports.comports():
            print(f"  {p.device}: {p.description}")
        print("\nAudio outputs:")
        print(sd.query_devices())
        return

    ser, port = open_serial(args.port)
    if ser is None:
        print("Could not open the CP2102. Plug it in, or run with --list and then --port COMx.")
        sys.exit(1)

    parser = Parser()
    cleaner = Cleaner(args.gate, args.lowcut)
    player = Player(args.gain)
    guard = FeedbackGuard(player, on=not args.noguard)
    echo = EchoSuppressor(margin=args.echo, on=not args.noecho)
    wav = None
    if args.wav:
        wav = wave.open(args.wav, "wb")
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(round(FS_IN))

    stream = None

    def start_output(choice):
        nonlocal stream
        if stream is not None:
            try:
                stream.stop()
                stream.close()
            except Exception:
                pass
            stream = None
        dev = find_output(choice)
        try:
            stream = sd.OutputStream(samplerate=FS_OUT, channels=1, dtype="float32",
                                     callback=player.callback, blocksize=512, device=dev)
            stream.start()
            name = sd.query_devices(dev if dev is not None else sd.default.device[1])["name"]
            print(f"Playing on: {name}")
        except Exception as e:
            print(f"Could not open that audio output ({e}). Press J or L to try again.")

    print(f"Listening on {port} at {BAUD} baud, gain {args.gain}, gate {args.gate}, "
          f"low-cut {args.lowcut} Hz.")
    print("Keys: J = jack, L = laptop speakers, + / - = volume, C = re-measure echo, Q = quit")
    start_output(args.out)
    if echo.on:
        print("Measuring the echo: stay quiet for 3 seconds (you will hear two beeps)...")
        echo.start_calibration()

    got = 0
    peak = 0.0
    last = time.time()
    try:
        while True:
            # ---- keys ----
            if msvcrt and msvcrt.kbhit():
                k = msvcrt.getwch().lower()
                if k == "j":
                    start_output("jack")
                    if echo.on:
                        print("New output: measuring the echo again, stay quiet (two beeps)...")
                        echo.start_calibration()
                elif k == "l":
                    start_output("laptop")
                    if echo.on:
                        print("New output: measuring the echo again, stay quiet (two beeps)...")
                        echo.start_calibration()
                elif k in "+=":
                    player.gain *= 1.25
                    guard.user_gain = player.gain
                    echo.c *= 1.5625                  # louder speaker, louder echo
                    print(f"gain {player.gain:.2f}")
                elif k == "-":
                    player.gain /= 1.25
                    guard.user_gain = player.gain
                    echo.c /= 1.5625
                    print(f"gain {player.gain:.2f}")
                elif k == "c" and echo.on:
                    print("Measuring the echo: stay quiet for 3 seconds (two beeps)...")
                    echo.start_calibration()
                elif k == "q":
                    break

            # ---- serial, with reconnect ----
            if ser is None:
                time.sleep(1.0)
                ser, port = open_serial(args.port)
                if ser is not None:
                    print(f"CP2102 back on {port}, continuing.")
                    parser = Parser()
                continue
            try:
                data = ser.read(4096)
            except (serial.SerialException, OSError):
                print("CP2102 dropped out. Waiting for it to come back...")
                try:
                    ser.close()
                except Exception:
                    pass
                ser = None
                continue

            if data:
                x = parser.feed(data)
                if len(x):
                    if echo.calibrating():
                        player.push(echo.cal_feed(x) / max(player.gain, 1e-3))
                        continue
                    x = cleaner.process(x)
                    x = echo.process(x, player.gain)
                    x = guard.process(x)
                    if len(x) == 0:
                        continue
                    player.push(x)
                    got += len(x)
                    peak = max(peak, float(np.max(np.abs(x))) * player.gain)
                    if wav:
                        wav.writeframes((np.clip(x * player.gain, -1, 1) * 32767).astype("<i2").tobytes())
            now = time.time()
            if now - last >= 1.0:
                rate = got / (now - last)
                bar = "#" * min(40, int(peak * 40))
                if peak >= 1.0:
                    bar = bar[:36] + "CLIP"
                state = "OK" if rate > 20000 else ("NO DATA" if rate < 100 else "LOW RATE")
                print(f"{rate:7.0f} samples/s  {state:8s}  level |{bar:<40s}|  dropouts {player.underruns}"
                      f"  echo muted {echo.blocked * echo.BLK / FS_IN * 100:3.0f}%")
                echo.blocked = 0
                got, peak, last = 0, 0.0, now
    except KeyboardInterrupt:
        pass
    finally:
        if stream is not None:
            stream.stop()
            stream.close()
        if ser is not None:
            ser.close()
        if wav:
            wav.close()
            print(f"Saved {args.wav}")


if __name__ == "__main__":
    main()
