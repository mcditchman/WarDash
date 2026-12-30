"""Builds WarDashDemo, a sealed copy of WarDash with made-up data, for screenshots.   usage: build.py <new folder named WarDashDemo>
Never released: tools/ is left out of the package."""
import os, sys, re
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.join(here, '..', '..'); out = sys.argv[1]
assert os.path.basename(os.path.normpath(out)) == 'WarDashDemo', 'the folder has to be called WarDashDemo'
toc = open(os.path.join(root, 'WarDash.toc'), encoding='utf8').read().splitlines()
files = [l.strip().replace('\\', '/') for l in toc if l.strip().endswith('.lua') and not l.startswith('#')]
def put(name, text):
    p = os.path.join(out, name); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, 'w', newline='\n', encoding='utf8').write(text)
def sealed(text): return 'setfenv(1, (select(2, ...)).ENV) ' + text
for f in files:
    text = open(os.path.join(root, f), encoding='utf8').read()
    assert not re.search(r'\b[sg]etfenv\b|\bloadstring\b', text), f
    if f == 'Core/Runtime.lua': text += '\nW.Every = function() return { Cancel = function() end } end -- (demo: the engine stands still)\n'
    put(f, sealed(text))
put('Seal.lua', open(os.path.join(here, 'Seal.lua'), encoding='utf8').read())
put('Demo.lua', sealed(open(os.path.join(here, 'Demo.lua'), encoding='utf8').read()))
version = next(l for l in toc if l.startswith('## Version'))
put('WarDashDemo.toc', '\n'.join(['## Interface: 16001', '## Title: WarDash Demo (screenshots only)',
    '## Notes: WarDash with made-up players. It sends nothing and saves nothing. Delete the WarDashDemo folder when you are done.', version,
    '## IconTexture: Interface\\Icons\\Spell_Shadow_Twilight', '', 'Seal.lua'] + [f.replace('/', '\\') for f in files] + ['Demo.lua', '']))
print(len(files), 'files')
