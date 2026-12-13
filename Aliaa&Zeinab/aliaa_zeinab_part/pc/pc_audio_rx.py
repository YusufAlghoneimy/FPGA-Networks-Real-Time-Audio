import serial
import wave

PORT = "COM5"        # Update to match Windows Device Manager -> Ports (COM & LPT)
BAUD = 115200
SAMPLE_RATE = 8138   # 48828.125 Hz / 6
SECONDS = 5
OUT_FILE = "fpga_audio.wav"

num_bytes = SAMPLE_RATE * SECONDS
print(f"Recording {SECONDS}s ({num_bytes} bytes) from {PORT} at {BAUD} baud...")

with serial.Serial(PORT, BAUD, timeout=2) as ser:
    ser.reset_input_buffer()
    raw = ser.read(num_bytes)

with wave.open(OUT_FILE, "wb") as wf:
    wf.setnchannels(1)
    wf.setsampwidth(1)          # 8-bit unsigned PCM
    wf.setframerate(SAMPLE_RATE)
    wf.writeframes(raw)

print(f"Saved {len(raw)} samples to {OUT_FILE}")
