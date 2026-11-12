"""Read-only captures from the installed owner app; never enters or saves data."""
import json
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ADB = r'C:\Users\user\AppData\Local\Android\sdk\platform-tools\adb.exe'
SERIAL = '4cd3434d'
OUT = Path('output/ux-audit/owner')
OUT.mkdir(parents=True, exist_ok=True)
manifest = []

def adb(*args):
    return subprocess.check_output([ADB, '-s', SERIAL, *args])

def state():
    adb('shell', 'uiautomator', 'dump', '/sdcard/smart-khata-audit.xml')
    data = adb('exec-out', 'cat', '/sdcard/smart-khata-audit.xml')
    return ET.fromstring(data)

def tap_node(node):
    x1, y1, x2, y2 = map(int, re.findall(r'\d+', node.attrib['bounds']))
    adb('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
    time.sleep(.6)

def tab(name):
    root = state()
    matches = [n for n in root.iter('node') if n.attrib.get('content-desc','').split('\n')[0] == name and 'Tab ' in n.attrib.get('content-desc','')]
    if len(matches) != 1:
        raise RuntimeError(f'Cannot identify tab {name}')
    tap_node(matches[0])

def shot(name):
    file = OUT / f'{name}.png'
    file.write_bytes(adb('exec-out', 'screencap', '-p'))
    root = state()
    ET.ElementTree(root).write(OUT / f'{name}.xml', encoding='utf-8')
    manifest.append({'id':name,'file':f'owner/{name}.png','source':'installed owner app 1.1.3; read-only navigation'})
    print(name, flush=True)

def label(text):
    root=state()
    found=[n for n in root.iter('node') if n.attrib.get('content-desc','').split('\n')[0]==text or n.attrib.get('text')==text]
    if not found:
        raise RuntimeError(f'Control not visible: {text}')
    tap_node(found[-1])

def back():
    adb('shell','input','keyevent','KEYCODE_BACK')
    time.sleep(.4)

def root_tab(name):
    adb('shell','am','force-stop','com.smartkhata.smart_khata_app')
    adb('shell','am','start','-W','-n','com.smartkhata.smart_khata_app/com.smartkhata.smart_khata_app.MainActivity')
    time.sleep(.6)
    tab(name)

def scenario(name, run):
    try: run()
    except Exception as e: print(f'SKIPPED {name}: {e}',flush=True)
    finally: (OUT/'manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')

adb('shell','am','start','-n','com.smartkhata.smart_khata_app/com.smartkhata.smart_khata_app.MainActivity')
for name in ['Home','Stock','Cash','History','More']:
    tab(name)
    shot('owner-'+name.lower())
tab('Home')
(OUT/'manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')

def trade_forms():
    for name in ['Sell','Buy']:
        root_tab('Home');label(name);shot('owner-'+name.lower()+'-empty');back()
scenario('trade forms',trade_forms)

def product_forms():
    root_tab('Stock')
    root=state()
    product=next(n for n in root.iter('node') if 'Airpod AIR 6' in n.attrib.get('content-desc',''))
    tap_node(product);shot('owner-product-detail')
    label('Edit product');shot('owner-edit-product')
    root=state();field=next(n for n in root.iter('node') if n.attrib.get('class')=='android.widget.EditText')
    tap_node(field);shot('owner-edit-keyboard');back();back()
    label('Product options');shot('owner-product-options');label('Archive product');shot('owner-archive-confirmation');label('Keep')
    label('Stock movements');shot('owner-stock-movements');back();back()
    label('Archived');shot('owner-archived-list')
    label('Stock options');shot('owner-stock-options');label('Add existing stock');shot('owner-existing-stock-form')
scenario('product forms',product_forms)

def cash_forms():
    for name in ['Add investment','Owner withdrawal','Record expense','Other income','Count cash']:
        root_tab('Cash');label(name);shot('owner-'+name.lower().replace(' ','-'));back()
scenario('cash forms',cash_forms)

def history_forms():
    root_tab('History');label('Filter history');shot('owner-history-filter');back()
scenario('history filter',history_forms)

def more_forms():
    root_tab('More');label('Reports');shot('owner-reports');back()
    label('Settings');shot('owner-settings');label('Advanced');shot('owner-settings-advanced');back()
    label('About Smart Khata');shot('owner-about');back()
    root=state();backup=next(n for n in root.iter('node') if n.attrib.get('content-desc','').startswith('Backup'))
    tap_node(backup);shot('owner-backup');label('Details');shot('owner-backup-details');back()
scenario('more forms',more_forms)
root_tab('Home')
