import math, sys
out = sys.argv[1]
OUT = "#1C1513"

def rr(x, y, w, h, r):
    return (f"M{x+r},{y} H{x+w-r} A{r},{r} 0 0 1 {x+w},{y+r} V{y+h-r} A{r},{r} 0 0 1 {x+w-r},{y+h} "
            f"H{x+r} A{r},{r} 0 0 1 {x},{y+h-r} V{y+r} A{r},{r} 0 0 1 {x+r},{y} Z")

SPINE = "M441,200 H453 V560 H441 Q427,560 427,546 V214 Q427,200 441,200 Z"
CASES = [(-14, "#B95726", "#794B31", "#F4C05F", "#B95726"),
         (-7, "#EA9026", "#B95726", "#F6DEAA", "#B95726"),
         (0, "#F4C05F", "#EA9026", "#F6DEAA", "#EA9026"),
         (7, "#EA9026", "#B95726", "#F6DEAA", "#B95726"),
         (14, "#B95726", "#794B31", "#F4C05F", "#B95726")]
LEG_L = "M258,794 H334 Q334,846 296,866 H270 Q258,866 258,854 Z"
LEG_R = "M766,794 H690 Q690,846 728,866 H754 Q766,866 766,854 Z"
PLAY = "M468,486 L600,562 L468,638 Z"

def p(d, fill=None, stroke=None, sw=None, alpha=None, fill_type=None):
    a = [f'android:pathData="{d}"']
    if fill: a.append(f'android:fillColor="{fill}"')
    if alpha is not None: a.append(f'android:fillAlpha="{alpha}"')
    if fill_type: a.append(f'android:fillType="{fill_type}"')
    if stroke:
        a += [f'android:strokeColor="{stroke}"', f'android:strokeWidth="{sw}"', 'android:strokeLineJoin="round"']
    return "<path " + " ".join(a) + " />"

def art():
    lines = []
    for rot, body, spine, insert, label in CASES:
        lines.append(f'<group android:rotation="{rot}" android:pivotX="512" android:pivotY="900">' if rot else "<group>")
        lines.append(p(rr(427, 200, 170, 360, 14), body, OUT, 8))
        lines.append(p(SPINE, spine, OUT, 8))
        lines.append(p(rr(463, 220, 116, 320, 8), insert, OUT, 7))
        lines.append(p(rr(477, 240, 88, 14, 7), label))
        lines.append("</group>")
    lines += [
        p(LEG_L, "#794B31", OUT, 9), p(LEG_R, "#794B31", OUT, 9),
        p(rr(236, 432, 552, 312, 34), "#794B31", OUT, 9),
        p(rr(236, 414, 552, 312, 34), "#F6DEAA", OUT, 9),
        p(PLAY, "#EA9026", OUT, 9),
        p(rr(290, 668, 444, 24, 12), "#794B31", OUT, 7),
        p(rr(290, 668, 270, 24, 12), "#EA9026", OUT, 7),
        p(rr(176, 744, 672, 52, 20), "#794B31", OUT, 9),
        p(rr(206, 760, 612, 12, 6), "#B95726"),
    ]
    return lines

def rotated_rr(x, y, w, h, r, deg, px=512, py=900):
    t = math.radians(deg)
    def R(ax, ay):
        dx, dy = ax - px, ay - py
        return (round(px + dx*math.cos(t) - dy*math.sin(t), 2), round(py + dx*math.sin(t) + dy*math.cos(t), 2))
    pts = [R(x+r, y), R(x+w-r, y), R(x+w, y+r), R(x+w, y+h-r), R(x+w-r, y+h), R(x+r, y+h), R(x, y+h-r), R(x, y+r)]
    s = f"M{pts[0][0]},{pts[0][1]} "
    for i in range(1, 8):
        cmd = "L" if i % 2 == 1 else f"A{r},{r} 0 0 1 "
        s += f"{cmd}{pts[i][0]},{pts[i][1]} " if i % 2 == 1 else f"{cmd}{pts[i][0]},{pts[i][1]} "
    s += f"A{r},{r} 0 0 1 {pts[0][0]},{pts[0][1]} Z"
    return s

def mono():
    cases = " ".join(rotated_rr(427, 200, 170, 360, 14, rot) for rot, *_ in CASES)
    card = rr(236, 414, 552, 312, 34) + " " + PLAY + " " + rr(290, 668, 444, 24, 12)
    return [
        p(cases, "#FFFFFFFF", alpha="0.55"),
        p(card, "#FFFFFFFF", fill_type="evenOdd"),
        p(rr(290, 668, 270, 24, 12), "#FFFFFFFF"),
        p(LEG_L + " " + LEG_R + " " + rr(176, 744, 672, 52, 20), "#FFFFFFFF"),
    ]

def vector(width, body, wrap=None):
    head = ('<?xml version="1.0" encoding="utf-8"?>\n'
            f'<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
            f'    android:width="{width}dp"\n    android:height="{width}dp"\n'
            '    android:viewportWidth="1024"\n    android:viewportHeight="1024">\n')
    ind = "    "
    lines = []
    if wrap:
        lines.append(ind + wrap)
        ind2 = ind * 2
    else:
        ind2 = ind
    depth = 0
    for l in body:
        if l.startswith("</group"):
            depth -= 1
        lines.append(ind2 + ind * depth + l)
        if l.startswith("<group"):
            depth += 1
    if wrap:
        lines.append(ind + "</group>")
    return head + "\n".join(lines) + "\n</vector>\n"

LAUNCH = '<group android:scaleX="0.7" android:scaleY="0.7" android:pivotX="512" android:pivotY="533" android:translateY="-21">'
open(f"{out}/enve_video_logo.xml", "w").write(vector(144, art()))
open(f"{out}/ic_launcher_foreground.xml", "w").write(vector(108, art(), LAUNCH))
open(f"{out}/ic_launcher_monochrome.xml", "w").write(vector(108, mono(), LAUNCH))
