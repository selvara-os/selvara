import sys, time
sys.path.insert(0, __import__("os").path.dirname(__file__))
from tvirt import *
with Session(sys.argv[1], outputs=2, tiling="off", compose="gpu") as s:
    print("xdisplay", s.xdisplay)
    s.client("one"); s.client("two", platform="xcb")
    s.tiling(True)
    time.sleep(1)
    snap = s.snapshot()
    for w in snap["windows"]: print(w["caption"], w["cls"], w["x"], w["y"], w["width"], w["height"], w["output"])
    print(snap["screens"])
    print(s.shot("smoke"))
