import serial
import numpy as np
import sounddevice as sd

PORT = "COM5"         # Update to match Windows Device Manager -> Ports (COM & LPT)
BAUD = 115200
SAMPLE_RATE = 8138
CHUNK = 256           # ~31 ms latency per block

ser = serial.Serial(PORT, BAUD, timeout=1)
ser.reset_input_buffer()

def audio_callback(outdata, frames, time_info, status):
    raw = ser.read(frames)
    if len(raw) < frames:
        outdata[:] = 0
        return
    samples = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) - 128.0) / 128.0
    outdata[:, 0] = samples

print(f"Playing live audio from {PORT}... Press Ctrl+C to stop.")
try:
    with sd.OutputStream(samplerate=SAMPLE_RATE, channels=1, blocksize=CHUNK, callback=audio_callback):
        while True:
            sd.sleep(500)
except KeyboardInterrupt:
    pass
finally:
    ser.close()
