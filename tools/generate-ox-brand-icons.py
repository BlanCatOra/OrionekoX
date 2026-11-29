#!/usr/bin/env python3
"""Export brand assets from flutter/assets/branding/ox_ears_white.xml (requires rsvg-convert and Pillow).

No runtime/build dependency: Android consumes the checked-in XML and raster exports.
The existing launcher alias names and bitmap resource contracts remain compatible.
"""
import argparse
from pathlib import Path
from io import BytesIO
import subprocess,xml.etree.ElementTree as ET
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
RES=ROOT/'TMessagesProj/src/main/res'
MARK = ROOT / 'flutter/assets/branding/ox_ears_white.xml'
NS='{http://schemas.android.com/apk/res/android}'
paths=[p.attrib[NS+'pathData'] for p in ET.parse(MARK).getroot().iter('path')]
DARK='#111315'
def svg(canvas=48,background=None,round_icon=False,foreground=False,empty=False):
    back=''
    if background:
        back=f'<circle cx="24" cy="24" r="24" fill="{background}"/>' if round_icon else f'<rect width="48" height="48" rx="12" fill="{background}"/>'
    mark=''.join(f'<path fill="white" d="{p}"/>' for p in paths)
    if foreground:mark='<g transform="translate(26.16 26.74) scale(1.16)">'+mark+'</g>'
    elif background:mark='<g transform="translate(4.8 4.7) scale(.8)">'+mark+'</g>'
    if empty:mark=''
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{canvas}" height="{canvas}" viewBox="0 0 {canvas} {canvas}">{back}{mark}</svg>'
def png(source,size):
    return subprocess.check_output(['rsvg-convert','--width',str(size),'--height',str(size)],input=source.encode())
def write(path,data):path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)
def xml(path,text):write(path,(text+'\n').encode())
# Adaptive and themed icon foregrounds share the exact welcome-page ear paths.
vector='<?xml version="1.0" encoding="utf-8"?>\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n    <group android:translateX="26.16" android:translateY="26.74" android:scaleX="1.16" android:scaleY="1.16">\n'+''.join(f'        <path android:fillColor="#FFFFFF" android:pathData="{p}" />\n' for p in paths)+'    </group>\n</vector>'


def export_flutter():
    flutter = ROOT / 'flutter'
    resources = flutter / 'android/app/src/main/res'
    drawable = resources / 'drawable'
    namespace = 'http://schemas.android.com/apk/res/android'
    header = '<?xml version="1.0" encoding="utf-8"?>'
    ears = '\n'.join(
        f'    <path android:fillColor="#FFFFFF" android:pathData="{path}" />'
        for path in paths
    )
    xml(drawable / 'ic_launcher_foreground.xml', vector)
    xml(drawable / 'ic_launcher_background.xml', f'''{header}
<shape xmlns:android="{namespace}">
    <solid android:color="{DARK}" />
</shape>''')
    xml(drawable / 'ic_notification.xml', f'''{header}
<vector xmlns:android="{namespace}"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="48" android:viewportHeight="48">
{ears}
</vector>''')
    for name, outline in (
        ('ic_launcher', 'M12,0 H36 A12,12 0 0,1 48,12 V36 A12,12 0 0,1 36,48 H12 A12,12 0 0,1 0,36 V12 A12,12 0 0,1 12,0 Z'),
        ('ic_launcher_round', 'M24,0 A24,24 0 1,1 24,48 A24,24 0 1,1 24,0 Z'),
    ):
        mark = '\n'.join(f'    {line}' for line in ears.splitlines())
        xml(resources / 'mipmap-anydpi' / f'{name}.xml', f'''{header}
<vector xmlns:android="{namespace}"
    android:width="48dp" android:height="48dp"
    android:viewportWidth="48" android:viewportHeight="48">
    <path android:fillColor="{DARK}" android:pathData="{outline}" />
    <group android:translateX="4.8" android:translateY="4.7" android:scaleX="0.8" android:scaleY="0.8">
{mark}
    </group>
</vector>''')
        xml(resources / 'mipmap-anydpi-v26' / f'{name}.xml', f'''{header}
<adaptive-icon xmlns:android="{namespace}">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>''')
    desktop = svg(background=DARK)
    xml(flutter / 'linux/desktop/orionekox.svg', desktop)
    write(flutter / 'assets/orionekox.png', png(desktop, 192))


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--flutter', action='store_true', help='Export Flutter Android and Linux assets.')
if parser.parse_args().flutter:
    export_flutter()
    raise SystemExit(0)

write(RES / 'drawable/ox_ears_white.xml', MARK.read_bytes())
xml(RES/'drawable/ox_launcher_foreground.xml',vector)
xml(RES/'drawable/icon_plane.xml',vector)
for name in ['icon_background','icon_background_round','icon_background_sa']:
    xml(RES/f'drawable/{name}.xml',f'<?xml version="1.0" encoding="utf-8"?>\n<shape xmlns:android="http://schemas.android.com/apk/res/android"><solid android:color="{DARK}" /></shape>')
adaptive='<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n    <background android:drawable="@drawable/icon_background_sa" />\n    <foreground android:drawable="@drawable/ox_launcher_foreground" />\n    <monochrome android:drawable="@drawable/ox_launcher_foreground" />\n</adaptive-icon>'
for name in ['ic_launcher','ic_launcher_round']:xml(RES/f'mipmap-anydpi-v26/{name}.xml',adaptive)
standalone=ROOT/'TMessagesProj_AppStandalone/src/main/res'
xml(standalone/'mipmap-anydpi-v26/ic_launcher_sa.xml',adaptive)
for density,scale in [('mdpi',1),('hdpi',1.5),('xhdpi',2),('xxhdpi',3),('xxxhdpi',4)]:
    size=round(48*scale)
    for name in ['ic_launcher','ic_launcher_round']:
        write(RES/f'mipmap-{density}/{name}.png',png(svg(background=DARK,round_icon=name.endswith('_round')),size))
    write(standalone/f'mipmap-{density}/ic_launcher_sa.png',png(svg(background=DARK),size))
    for name in ['icon_foreground','icon_foreground_round','icon_foreground_sa']:
        write(RES/f'mipmap-{density}/{name}.png',png(svg(canvas=108,foreground=True),round(108*scale)))
    for name in ['icon_background_clip','icon_background_clip_round']:
        write(RES/f'mipmap-{density}/{name}.png',png(svg(background=DARK,round_icon=name.endswith('_round'),empty=True),size))
    # Existing callers decode ic_launcher_dr as Bitmap; retain that resource contract.
    image=Image.open(BytesIO(png(svg(background=DARK),size)))
    path=RES/f'drawable-{density}/ic_launcher_dr.webp';image.save(path,format='WEBP',lossless=True,exact=True)
    # Notification identity is an alpha-only white silhouette, tinted by SystemUI.
    image=Image.open(BytesIO(png(svg(),round(24*scale))))
    path=RES/f'drawable-{density}/notification.webp';image.save(path,format='WEBP',lossless=True,exact=True)
for name in ['icon_background_clip','icon_background_clip_round']:
    path=RES/f'drawable/{name}.webp'
    Image.open(BytesIO(png(svg(background=DARK,round_icon=name.endswith('_round'),empty=True),48))).save(path,format='WEBP',lossless=True,exact=True)
print('Exported launcher/adaptive/monochrome/notification/bitmap identity from',len(paths),'canonical ear paths')
