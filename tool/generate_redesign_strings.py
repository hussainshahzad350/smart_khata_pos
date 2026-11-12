"""Generate dependency-free English accessors from the redesign ARB messages."""
import json
import re
from pathlib import Path
root = Path(__file__).resolve().parents[1]
source = json.loads((root / 'lib/l10n/app_en.arb').read_text(encoding='utf-8'))
lines = ['// Generated from app_en.arb by tool/generate_redesign_strings.py.', '// English only; no localization runtime dependency.', 'abstract final class R {']
def quoted(value):
    return json.dumps(value, ensure_ascii=False).replace('$', r'\$')
for key, value in source.items():
    if key.startswith('@'):
        continue
    if ', plural,' in value:
        plural = re.fullmatch(r'\{count, plural, =1\{([^{}]*)\} other\{\{count\} ([^{}]*)\}\}', value)
        if not plural:
            raise ValueError('Unsupported English plural: ' + key)
        lines.append(f'  static String {key}(int count) => count == 1 ? {quoted(plural[1])} : "$count {plural[2]}";')
    else:
        args = list(dict.fromkeys(re.findall(r'\{(\w+)\}', value)))
        if args:
            rendered = quoted(value)
            for arg in args:
                rendered = rendered.replace('{' + arg + '}', '${' + arg + '}')
            rendered = re.sub(r'\$\{(\w+)\}(?!\w)', lambda match: '$' + match.group(1), rendered)
            params = ', '.join(('int ' if arg in ['count', 'quantity'] else 'String ') + arg for arg in args)
            lines.append(f'  static String {key}({params}) => {rendered};')
        else:
            lines.append(f'  static const {key} = {quoted(value)};')
lines.append('}')
(root / 'lib/l10n/redesign_strings.dart').write_text('\n'.join(lines) + '\n', encoding='utf-8')
