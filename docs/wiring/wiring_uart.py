"""Wiring for the laptop-audio design (CP2102) on two RZ-EasyFPGA A2.2 boards: pins and wires only."""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Circle
plt.rcParams["font.family"] = "Liberation Sans"
fig, ax = plt.subplots(figsize=(13.2, 12.4))
ax.set_xlim(0, 134); ax.set_ylim(0, 124); ax.axis("off"); ax.invert_yaxis()
LW = 1.2
def box(x, y, w, h, title, ty, fs=12):
    ax.add_patch(Rectangle((x, y), w, h, fill=False, lw=LW))
    ax.text(x + w / 2, ty, title, ha="center", va="center", fontsize=fs)
def hwire(x0, x1, y, pin_l, num, pin_r):
    ax.plot([x0, x1], [y, y], "k", lw=LW)
    ax.text(x0 - 0.8, y, pin_l, ha="right", va="center", fontsize=9)
    ax.text(x0 + 0.7, y - 0.9, num, ha="left", va="bottom", fontsize=9)
    ax.text(x1 + 0.8, y, pin_r, ha="left", va="center", fontsize=9)
def ground(x, y):
    for dx, dy in ((1.6, 0), (1.0, 0.7), (0.4, 1.4)):
        ax.plot([x - dx, x + dx], [y + dy, y + dy], "k", lw=LW)

# FPGA 1 and the mic
box(6, 4, 34, 44, "FPGA 1  RZ-EasyFPGA", 7.5)
ax.text(23, 10.6, "header P1", ha="center", va="center", fontsize=10)
box(84, 4, 20, 31, "INMP441", 8)
for y, gp, n, p in [(12, "PIN_141", "24", "SCK"), (17.5, "PIN_143", "26", "WS"),
                    (23, "PIN_1", "28", "SD"), (28.5, "3.3 V", "35", "VDD"), (34, "GND", "1", "GND")]:
    hwire(40, 84, y, gp, n, p)
ax.text(103.2, 23, "L/R", ha="right", va="center", fontsize=9)
ax.plot([104, 110], [23, 23], "k", lw=LW); ax.plot([110, 110], [23, 25], "k", lw=LW); ground(110, 25)

# link: P1-23, 25, 27 and GND P1-2, straight across
box(6, 70, 34, 50, "FPGA 2  RZ-EasyFPGA", 84.5)
ax.text(23, 87.6, "header P1", ha="center", va="center", fontsize=10)
for i, (g, n, sig) in enumerate([("PIN_138", "23", "SCLK"), ("PIN_142", "25", "MOSI"),
                                 ("PIN_144", "27", "CS"), ("GND", "2", "GND")]):
    x = 11 + i * 7.5
    ax.plot([x, x], [48, 70], "k", lw=LW)
    ax.text(x, 46.8, g, rotation=90, ha="center", va="bottom", fontsize=8)
    ax.text(x + 0.5, 49.2, n, ha="left", va="top", fontsize=8)
    ax.text(x + 0.5, 69.2, n, ha="left", va="bottom", fontsize=8)
    ax.text(x, 71.2, g, rotation=90, ha="center", va="top", fontsize=8)
    ax.text(x + 0.5, 59, sig, rotation=90, ha="left", va="center", fontsize=8)

# FPGA 2, the CP2102 and the laptop
box(6, 70, 34, 50, "FPGA 2  RZ-EasyFPGA", 84.5)
ax.patches[-1].remove()
box(84, 94, 20, 20, "CP2102", 98)
for y, gp, n, p in [(104, "PIN_3", "30", "RXD"), (110, "GND", "1", "GND")]:
    hwire(40, 84, y, gp, n, p)
ax.plot([104, 117], [104, 104], "k", lw=LW)
ax.text(105, 103.1, "USB", ha="left", va="bottom", fontsize=9)
box(117, 98, 15, 12, "Laptop", 104, fs=10)
fig.savefig("docs/wiring/wiring_uart.png", dpi=110, bbox_inches="tight", pad_inches=0.15)
fig.savefig("docs/wiring/wiring_uart.pdf", bbox_inches="tight", pad_inches=0.15)
print("ok")
