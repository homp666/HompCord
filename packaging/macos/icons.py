"""Rebuild the test font with fonttools and an unpacked lucide-static 0.468.0."""
import re
import sys
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable
from fontTools import subset

source = Path(sys.argv[1]) / 'font'
root = Path(__file__).resolve().parents[2]
font = TTFont(source / 'lucide.ttf', recalcTimestamp=False)
icons = {name: font.getBestCmap()[int(code, 16)] for name, code in
         re.findall(r'\.icon-([\w-]+):before \{ content: "\\(\w+)"', (source / 'lucide.css').read_text())}
aliases = dict(pair.split(':') for pair in """
user-circle:circle-user add-person:user-plus external:external-link recent:history star-filled:star left:arrow-left open:external-link contact:contact poll:chart-column announcement:megaphone forum:messages-square stage:mic thread:messages-square threads:messages-square
gif:image boost:rocket friends:users-round phone-call:phone-call group-plus:user-plus badge:badge-check
orbs:orbit user-circle-filled:circle-user-round chevron-small-right:chevron-right chevron-small-left:chevron-left
arrows-up-down:arrow-up-down filters:sliders-horizontal embed:code polls:chart-column robot:bot
speaker-low:volume-1 deny:ban chat-x:message-square-x window-launch:external-link save-media:download
list-view:list x-small-bold:x x-small:x language:languages circle-info:info eye-slash:eye-off
game-controller:gamepad-2 bolt:zap apps:layout-grid sticker-small:sticker chat:message-circle dpad:gamepad
user-play:user-round-check desktop:monitor mobile:smartphone roblox:gamepad xbox:gamepad playstation:gamepad
vr-headset:glasses android:smartphone invite:user-plus deafened:volume-x voice:volume-2
text-lock:lock-keyhole voice-lock:lock-keyhole announcement-lock:lock-keyhole forum-lock:lock-keyhole
bell-slash:bell-off leave:log-out edit:pencil unpin:pin-off unread:mail-open open-external:external-link
speak:speech delete:trash-2 id:id-card emoji:smile chevron:chevron-right add:plus more:ellipsis
plugin:puzzle message:message-square audio:file-audio people:users close:x back:arrow-left
forward-nav:arrow-right help:circle-help game:gamepad-2 profile:circle-user star-outline:star
nitro:rocket shop:shopping-bag quests:trophy mute:volume-x screen:monitor-up exit-fullscreen:minimize
speaker-off:volume-x hang-up:phone-off waveform:audio-lines soundboard:audio-waveform
""".split())
mapping = {}
for path in (root / 'apps/hompcord/src').rglob('*.rs'):
    for name, code in re.findall(r'const (\w+): &str = "\\u\{([EF][0-9A-F]{3,4})\}"', path.read_text()):
        name = name.lower().replace('_', '-').removeprefix("glyph-").removeprefix("g-")
        glyph = icons.get(aliases.get(name, name))
        if not glyph:
            print('No match:', name)
            continue
        mapping[int(code, 16)] = glyph
for code in (root / 'apps/hompcord/src/style.rs').read_text().split('pub mod icon {')[1].split('\n}')[0].splitlines():
    if 'pub const ' in code and '\\u{' in code:
        assert int(code.split('\\u{')[1].split('}')[0],16) in mapping, code
sub = subset.Subsetter()
sub.populate(glyphs=set(mapping.values()))
sub.subset(font)
font['cmap'].tables = []
for fmt, enc in [(4,1), (12,10)]:
    table = CmapSubtable.newSubtable(fmt)
    table.platformID, table.platEncID, table.language = 3, enc, 0
    table.cmap = {k:v for k,v in mapping.items() if fmt == 12 or k < 65536}
    font['cmap'].tables.append(table)
out = Path(__file__).with_name('lucide-hompcord.ttf')
font.save(out)
assert set(TTFont(out).getBestCmap()) == set(mapping)
print(len(mapping), 'icon code points')
