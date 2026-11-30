#!/usr/bin/env python3
"""Export Android and Linux brand assets from the Flutter ear vector."""
import argparse
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MARK = ROOT / 'flutter/assets/branding/ox_ears_white.xml'
ANDROID = 'http://schemas.android.com/apk/res/android'
DARK = '#111315'


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def xml(path, text):
    write(path, (text + '\n').encode())


def export_flutter():
    flutter = ROOT / 'flutter'
    resources = flutter / 'android/app/src/main/res'
    drawable = resources / 'drawable'
    header = '<?xml version="1.0" encoding="utf-8"?>'
    paths = [
        path.attrib[f'{{{ANDROID}}}pathData']
        for path in ET.parse(MARK).getroot().iter('path')
    ]
    ears = '\n'.join(
        f'    <path android:fillColor="#FFFFFF" android:pathData="{path}" />'
        for path in paths
    )
    foreground = '\n'.join(f'    {line}' for line in ears.splitlines())
    xml(drawable / 'ic_launcher_foreground.xml', f'''{header}
<vector xmlns:android="{ANDROID}" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <group android:translateX="26.16" android:translateY="26.74" android:scaleX="1.16" android:scaleY="1.16">
{foreground}
    </group>
</vector>''')
    xml(drawable / 'ic_launcher_background.xml', f'''{header}
<shape xmlns:android="{ANDROID}">
    <solid android:color="{DARK}" />
</shape>''')
    xml(drawable / 'ic_notification.xml', f'''{header}
<vector xmlns:android="{ANDROID}"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="48" android:viewportHeight="48">
{ears}
</vector>''')
    for name, outline in (
        ('ic_launcher', 'M12,0 H36 A12,12 0 0,1 48,12 V36 A12,12 0 0,1 36,48 H12 A12,12 0 0,1 0,36 V12 A12,12 0 0,1 12,0 Z'),
        ('ic_launcher_round', 'M24,0 A24,24 0 1,1 24,48 A24,24 0 1,1 24,0 Z'),
    ):
        xml(resources / 'mipmap-anydpi' / f'{name}.xml', f'''{header}
<vector xmlns:android="{ANDROID}"
    android:width="48dp" android:height="48dp"
    android:viewportWidth="48" android:viewportHeight="48">
    <path android:fillColor="{DARK}" android:pathData="{outline}" />
    <group android:translateX="4.8" android:translateY="4.7" android:scaleX="0.8" android:scaleY="0.8">
{foreground}
    </group>
</vector>''')
        xml(resources / 'mipmap-anydpi-v26' / f'{name}.xml', f'''{header}
<adaptive-icon xmlns:android="{ANDROID}">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>''')
    desktop_mark = ''.join(f'<path fill="white" d="{path}"/>' for path in paths)
    desktop = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">'
        f'<rect width="48" height="48" rx="12" fill="{DARK}"/>'
        f'<g transform="translate(4.8 4.7) scale(.8)">{desktop_mark}</g></svg>'
    )
    xml(flutter / 'linux/desktop/orionekox.svg', desktop)
    bitmap = subprocess.check_output(
        ['rsvg-convert', '--width', '192', '--height', '192'], input=desktop.encode()
    )
    write(flutter / 'assets/orionekox.png', bitmap)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--flutter', action='store_true', help=argparse.SUPPRESS)
    parser.parse_args()
    export_flutter()
