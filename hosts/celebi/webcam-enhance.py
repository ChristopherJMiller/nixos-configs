"""On-demand "enhanced" webcam.

Feeds a v4l2loopback device with a denoised, colour-corrected copy of the
real webcam, but only while some app has the loopback device open. Apps are
noticed through inotify open/close events on the device node, so when idle
this just blocks on one read: the real camera (and its LED) stays off until
an app actually picks the enhanced camera.
"""

import fcntl
import os
import select
import struct
import subprocess
import sys
import time

from inotify_simple import INotify, flags

LOOPBACK = os.environ["WEBCAM_LOOPBACK"]
CAMERA = os.environ["WEBCAM_CAMERA"]
FFMPEG = os.environ["WEBCAM_FFMPEG"]
WIDTH = int(os.environ["WEBCAM_WIDTH"])
HEIGHT = int(os.environ["WEBCAM_HEIGHT"])
FILTERS = os.environ["WEBCAM_FILTERS"]
# Optional override, re-read each time the camera starts, for tuning the
# filters by eye without a rebuild.
FILTERS_OVERRIDE = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "webcam-enhance",
    "filters",
)
CAPTURE_SIZE = "1920x1080"

# Chromium-based apps open every camera for a moment just to list them, so
# only wake the real camera once an app has held the device this long.
START_DELAY = 1.0
# Keep the camera running briefly after the last app closes; apps often
# reopen the device straight away when switching resolution.
STOP_DELAY = 3.0
RETRY_DELAY = 5.0
PLACEHOLDER_INTERVAL = 0.1

FRAME_SIZE = WIDTH * HEIGHT * 2  # YUYV

VIDIOC_S_FMT = 0xC0D05605  # _IOWR('V', 5, struct v4l2_format), 208 bytes
V4L2_BUF_TYPE_VIDEO_OUTPUT = 2
V4L2_PIX_FMT_YUYV = int.from_bytes(b"YUYV", "little")
V4L2_FIELD_NONE = 1
V4L2_COLORSPACE_SRGB = 8
V4L2_PIX_FMT_PRIV_MAGIC = 0xFEEDCAFE  # marks ycbcr_enc/quantization as set
V4L2_YCBCR_ENC_601 = 1
V4L2_QUANTIZATION_LIM_RANGE = 2


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def set_format(fd):
    # struct v4l2_format: u32 type, 4 bytes padding (the union is 8-aligned),
    # then struct v4l2_pix_format's twelve u32 fields.
    fmt = bytearray(208)
    struct.pack_into(
        "<I4x12I",
        fmt,
        0,
        V4L2_BUF_TYPE_VIDEO_OUTPUT,
        WIDTH,
        HEIGHT,
        V4L2_PIX_FMT_YUYV,
        V4L2_FIELD_NONE,
        WIDTH * 2,
        FRAME_SIZE,
        V4L2_COLORSPACE_SRGB,
        V4L2_PIX_FMT_PRIV_MAGIC,
        0,
        V4L2_YCBCR_ENC_601,
        V4L2_QUANTIZATION_LIM_RANGE,
        0,
    )
    fcntl.ioctl(fd, VIDIOC_S_FMT, fmt)


def read_filters():
    try:
        with open(FILTERS_OVERRIDE) as f:
            return f.read().strip() or FILTERS
    except FileNotFoundError:
        return FILTERS


def start_camera():
    filters = read_filters()
    log(f"enhanced camera in use, starting {CAMERA} with: {filters}")
    # Downscale first: averaging 1080p down to 720p is itself the cheapest
    # grain reduction, and the filters then run on fewer pixels. The camera
    # sends full-range JPEG; apps expect limited-range YUYV.
    vf = f"scale={WIDTH}:{HEIGHT}:flags=area:out_range=tv,{filters},format=yuyv422"
    proc = subprocess.Popen(
        [
            FFMPEG,
            "-hide_banner",
            "-loglevel", "error",
            "-nostdin",
            # No input probing or frame-threaded decoding: each frame goes
            # straight through instead of queueing behind others.
            "-fflags", "nobuffer",
            "-flags", "low_delay",
            "-probesize", "32",
            "-analyzeduration", "0",
            "-threads", "1",
            "-f", "v4l2",
            "-input_format", "mjpeg",
            "-video_size", CAPTURE_SIZE,
            "-framerate", "30",
            "-i", CAMERA,
            "-vf", vf,
            "-f", "rawvideo",
            "pipe:1",
        ],
        stdout=subprocess.PIPE,
    )
    # Fewer, larger reads per 1.8 MB frame.
    fcntl.fcntl(proc.stdout.fileno(), fcntl.F_SETPIPE_SZ, 1 << 20)
    return proc


def stop_camera(proc):
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def main():
    out = os.open(LOOPBACK, os.O_WRONLY)
    set_format(out)
    placeholder = bytes([16, 128]) * (WIDTH * HEIGHT)  # black
    # With exclusive_caps=1 the device only shows up as a camera once its
    # producer has written a frame.
    os.write(out, placeholder)

    # Watch only after our own open, so it isn't counted as an app.
    inotify = INotify()
    inotify.add_watch(LOOPBACK, flags.OPEN | flags.CLOSE_WRITE | flags.CLOSE_NOWRITE)

    consumers = 0
    changed_at = time.monotonic()  # last switch between "no apps" and "some"
    proc = None
    streaming = False
    retry_at = 0.0
    last_placeholder = 0.0
    frame = bytearray(FRAME_SIZE)
    view = memoryview(frame)
    filled = 0

    while True:
        rlist = [inotify.fileno()]
        if proc:
            rlist.append(proc.stdout.fileno())
        idle = consumers == 0 and proc is None
        ready, _, _ = select.select(rlist, [], [], None if idle else PLACEHOLDER_INTERVAL)

        if inotify.fileno() in ready:
            before = consumers
            for event in inotify.read(timeout=0):
                if event.mask & flags.IGNORED:
                    sys.exit(f"{LOOPBACK} went away")
                if event.mask & flags.OPEN:
                    consumers += 1
                else:
                    consumers = max(0, consumers - 1)
            if (before == 0) != (consumers == 0):
                changed_at = time.monotonic()

        if proc and proc.stdout.fileno() in ready:
            n = os.readv(proc.stdout.fileno(), [view[filled:]])
            if n == 0:
                log(f"camera pipeline exited with {proc.wait()}, retrying in {RETRY_DELAY:.0f}s")
                proc, streaming, filled = None, False, 0
                retry_at = time.monotonic() + RETRY_DELAY
            else:
                filled += n
                if filled == FRAME_SIZE:
                    os.write(out, frame)
                    filled, streaming = 0, True

        now = time.monotonic()
        if consumers > 0 and proc is None and now - changed_at >= START_DELAY and now >= retry_at:
            proc, filled = start_camera(), 0
        elif consumers == 0 and proc and now - changed_at >= STOP_DELAY:
            log("enhanced camera no longer in use, stopping")
            stop_camera(proc)
            proc, streaming, filled = None, False, 0

        if consumers > 0 and not streaming and now - last_placeholder >= PLACEHOLDER_INTERVAL:
            os.write(out, placeholder)
            last_placeholder = now


if __name__ == "__main__":
    main()
