import json, os, re, hashlib
from collections import Counter, defaultdict

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.join(ROOT, 'tests', 'audit_static_09.json')

EXCLUDE_DIRS = {'.godot', 'build', '__pycache__'}

def walk_files():
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in EXCLUDE_DIRS]
        for f in files:
            p = os.path.join(base, f)
            rel = os.path.relpath(p, ROOT).replace('\\', '/')
            yield rel, p

files = list(walk_files())

by_ext = Counter()
bytes_by_ext = Counter()
for rel, p in files:
    ext = os.path.splitext(rel)[1].lower() or '(none)'
    by_ext[ext] += 1
    bytes_by_ext[ext] += os.path.getsize(p)

gd_files = [(rel, p) for rel, p in files if rel.endswith('.gd')]
py_files = [(rel, p) for rel, p in files if rel.endswith('.py')]
json_files = [(rel, p) for rel, p in files if rel.endswith('.json')]
tscn_files = [(rel, p) for rel, p in files if rel.endswith('.tscn')]
asset_exts = {'.png', '.ttf', '.otf', '.wav', '.ogg', '.mp3', '.svg', '.jpg', '.jpeg', '.webp'}
assets = [(rel, p) for rel, p in files if os.path.splitext(rel)[1].lower() in asset_exts]

def read_text(p):
    try:
        with open(p, 'r', encoding='utf-8', errors='replace') as f:
            return f.read()
    except Exception:
        return ''

gd_stats = []
func_lengths = []
signal_decls = []
connects = []
emits = []
ui_state_writes = []
time_sources = []
refs_by_file = {}
key_hits = []

pending_func = None
for rel, p in gd_files:
    text = read_text(p)
    lines = text.splitlines()
    code_lines = sum(1 for l in lines if l.strip() and not l.strip().startswith('#'))
    total_lines = len(lines)
    classes = re.findall(r'^\s*class_name\s+(\w+)', text, re.M)
    extends = re.findall(r'^\s*extends\s+([\w\."]+)', text, re.M)
    funcs = []
    cur = None
    for i, l in enumerate(lines, 1):
        m = re.match(r'^func\s+([A-Za-z_]\w*)\s*\(', l)
        if m:
            if cur:
                funcs.append(cur)
            cur = [m.group(1), i, 1]
        elif cur is not None:
            if l.strip() and not l.strip().startswith('#'):
                cur[2] += 1
    if cur:
        funcs.append(cur)
    for name, line, glen in funcs:
        func_lengths.append({'file': rel, 'func': name, 'line': line, 'code_lines': glen})
    for m in re.finditer(r'^\s*signal\s+(\w+)', text, re.M):
        signal_decls.append({'file': rel, 'signal': m.group(1)})
    for m in re.finditer(r'(\w+)\.connect\(\s*([\w\."]+)', text):
        connects.append({'file': rel, 'target': m.group(1), 'handler': m.group(2)})
    for m in re.finditer(r'(\w+)\.emit\(', text):
        emits.append({'file': rel, 'signal': m.group(1)})
    # naive UI writes: assignment to known manager/state property via get_node vars
    if rel.startswith('ui/') or rel.startswith('scripts/ui/'):
        for i, l in enumerate(lines, 1):
            if re.search(r'\b(gs|game_state|world_manager|wm|quest_manager|qm|system_manager|sysm)\.\w+\s*(=|\+=|-=)', l):
                ui_state_writes.append({'file': rel, 'line': i, 'text': l.strip()[:160]})
    for i, l in enumerate(lines, 1):
        if 'TickManager' in l or 'tick.connect' in l or '_process(' in l and 'delta' in l:
            if 'tick.connect' in l or 'on_main_tick' in l or 'advance_world_days' in l:
                time_sources.append({'file': rel, 'line': i, 'text': l.strip()[:160]})
    refs = sorted(set(re.findall(r'res://[\w\-./]+', text)))
    refs_by_file[rel] = refs
    if re.search(r'(?i)(api_key|sk-[A-Za-z0-9]{8,}|OPENAI_API_KEY\s*=)', text):
        for i, l in enumerate(lines, 1):
            if re.search(r'(?i)(api_key|sk-[A-Za-z0-9]{8,}|OPENAI_API_KEY\s*=)', l):
                key_hits.append({'file': rel, 'line': i, 'text': l.strip()[:160]})
    gd_stats.append({
        'file': rel, 'total_lines': total_lines, 'code_lines': code_lines,
        'class_name': classes[0] if classes else '', 'extends': extends[0] if extends else '',
        'func_count': len(funcs), 'refs': refs,
    })

test_gd = [g for g in gd_stats if g['file'].startswith('tests/') or g['file'].startswith('tests\\')]
prod_gd = [g for g in gd_stats if g not in test_gd]

json_stats = {}
for rel, p in json_files:
    text = read_text(p)
    try:
        data = json.loads(text)
    except Exception as e:
        json_stats[rel] = {'parse_error': str(e), 'bytes': len(text.encode('utf-8'))}
        continue
    info = {'bytes': len(text.encode('utf-8')), 'type': type(data).__name__}
    if isinstance(data, dict):
        info['top_keys'] = list(data.keys())[:40]
        for k, v in data.items():
            if isinstance(v, (list, dict)):
                info['count_' + k] = len(v)
    json_stats[rel] = info

# class -> file map and reference edges (class_name mentions in files)
class_map = {g['class_name']: g['file'] for g in gd_stats if g['class_name']}
edges = []
for g in gd_stats:
    text = read_text(os.path.join(ROOT, g['file']))
    for cn, cf in class_map.items():
        if cf == g['file']:
            continue
        if re.search(r'\b' + re.escape(cn) + r'\b', text):
            edges.append({'from': g['file'], 'to': cf, 'class': cn})

# signal provider -> consumer
signal_providers = defaultdict(list)
for e in emits:
    signal_providers[e['signal']].append(e['file'])

out = {
    'root': ROOT,
    'file_count_excluding_godot': len(files),
    'by_ext': dict(by_ext.most_common()),
    'bytes_by_ext': dict(bytes_by_ext.most_common()),
    'counts': {
        'gd_files': len(gd_files), 'gd_prod_files': len(prod_gd), 'gd_test_files': len(test_gd),
        'py_files': len(py_files), 'json_files': len(json_files), 'tscn_files': len(tscn_files),
        'asset_files': len(assets), 'png_files': by_ext.get('.png', 0),
        'ttf_files': by_ext.get('.ttf', 0), 'audio_files': by_ext.get('.wav', 0) + by_ext.get('.ogg', 0) + by_ext.get('.mp3', 0),
    },
    'lines': {
        'gd_total': sum(g['total_lines'] for g in gd_stats),
        'gd_code': sum(g['code_lines'] for g in gd_stats),
        'gd_prod_code': sum(g['code_lines'] for g in prod_gd),
        'gd_test_code': sum(g['code_lines'] for g in test_gd),
        'py_total': sum(len(read_text(p).splitlines()) for _, p in py_files),
    },
    'largest_gd_files': sorted([{'file': g['file'], 'lines': g['total_lines'], 'code_lines': g['code_lines'], 'funcs': g['func_count']} for g in gd_stats], key=lambda x: -x['lines'])[:25],
    'largest_functions': sorted(func_lengths, key=lambda x: -x['code_lines'])[:30],
    'managers': [{'file': g['file'], 'class_name': g['class_name'], 'lines': g['total_lines'], 'funcs': g['func_count'], 'extends': g['extends']} for g in gd_stats if g['class_name'] and ('Manager' in g['class_name'] or 'Simulation' in g['class_name'] or 'Controller' in g['class_name'] or 'Instance' in g['class_name'] or g['class_name'] in ('GameState', 'SaveManager', 'AIServiceClient', 'TickManager', 'BuildingManager'))],
    'signals_declared': len(signal_decls),
    'signal_declarations': signal_decls,
    'signal_connects': connects,
    'signal_emits': emits,
    'ui_state_writes': ui_state_writes,
    'time_sources': time_sources,
    'api_key_hits': key_hits,
    'tscn_list': [r for r, _ in tscn_files],
    'classes': class_map,
    'dependency_edges_count': len(edges),
    'dependency_edges': edges,
    'json_stats': json_stats,
    'test_files': sorted([g['file'] for g in test_gd]),
    'py_files': [r for r, _ in py_files],
    'asset_counts_by_dir': dict(Counter(os.path.dirname(r).split('/')[0] + '/' + (os.path.dirname(r).split('/')[1] if '/' in os.path.dirname(r) else '') for r, _ in assets)),
    'script_audit_note': 'Static regex based statistics; function lengths are contiguous code lines between top-level func declarations.',
}
with open(OUT, 'w', encoding='utf-8') as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
print('written', OUT)
print(json.dumps(out['counts'], ensure_ascii=False))
print(json.dumps(out['lines'], ensure_ascii=False))
print('largest:', [(x['file'], x['lines']) for x in out['largest_gd_files'][:10]])
print('funcs:', [(x['file'], x['func'], x['code_lines']) for x in out['largest_functions'][:10]])
print('api_key_hits:', len(key_hits), key_hits[:5])
print('ui_state_writes:', len(ui_state_writes), ui_state_writes[:8])
print('time_sources:', len(time_sources), time_sources[:8])
