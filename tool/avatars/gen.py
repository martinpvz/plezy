# Kinora avatar catalog: 100x100 flat vector avatars, circle-clipped.
import json, math
D='#1a1a1a'
def eyes(y=52, dx=10, r=4, cx=50, col=D):
    return (f'<circle cx="{cx-dx}" cy="{y}" r="{r}" fill="{col}"/><circle cx="{cx+dx}" cy="{y}" r="{r}" fill="{col}"/>'
            f'<circle cx="{cx-dx+r*.35}" cy="{y-r*.35}" r="{r*.32}" fill="#fff"/><circle cx="{cx+dx+r*.35}" cy="{y-r*.35}" r="{r*.32}" fill="#fff"/>')
def blush(y=60, dx=17, cx=50, op=.45):
    return f'<ellipse cx="{cx-dx}" cy="{y}" rx="5" ry="3" fill="#ff7aa2" opacity="{op}"/><ellipse cx="{cx+dx}" cy="{y}" rx="5" ry="3" fill="#ff7aa2" opacity="{op}"/>'
def smile(y=62, w=6, cx=50, col=D, sw=2.6):
    return f'<path d="M{cx-w} {y} Q{cx} {y+w*.9} {cx+w} {y}" fill="none" stroke="{col}" stroke-width="{sw}" stroke-linecap="round"/>'
def bg(a, b):
    return ('<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">'
            f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient></defs>'
            '<rect width="100" height="100" fill="url(#g)"/>')
K=('<path transform="translate(27 27) scale(.0504)" fill="{c}" d="M436 218 C436 338.4 338.4 436 218 436 C97.6 436 0 338.4 0 218 C0 97.6 97.6 0 218 0 C338.4 0 436 97.6 436 218 Z M24 476 L174 476 C187.25 476 198 486.75 198 500 L198 888 C198 901.25 187.25 912 174 912 L24 912 C10.75 912 0 901.25 0 888 L0 500 C0 486.75 10.75 476 24 476 Z M262 476 L412 476 C425.25 476 436 486.75 436 500 L436 888 C436 901.25 425.25 912 412 912 L262 912 C248.75 912 238 901.25 238 888 L238 500 C238 486.75 248.75 476 262 476 Z M543.77 6.1 L841.54 178.98 C855.44 187.06 864 201.92 864 218 C864 234.08 855.44 248.94 841.54 257.02 L543.77 429.9 C529.82 438 512.59 438.04 498.61 429.98 C484.62 421.93 476 407.02 476 390.88 L476 45.12 C476 28.98 484.62 14.07 498.61 6.02 C512.59 -2.04 529.82 -2 543.77 6.1 Z M476 888 L476 500.7 C476 494.09 478.72 487.78 483.53 483.24 C488.34 478.71 494.8 476.36 501.4 476.74 C722.2 489.62 898.38 665.8 911.26 886.6 C911.64 893.2 909.29 899.66 904.76 904.47 C900.22 909.28 893.91 912 887.3 912 L500 912 C486.75 912 476 901.25 476 888 Z"/>')

A = {}
# ---------- Criaturas
A['zorro'] = ('Zorro', bg('#1f6f78','#0e3a44') +
  '<path d="M18 30 L36 14 L46 34 Z" fill="#e8692a"/><path d="M82 30 L64 14 L54 34 Z" fill="#e8692a"/>'
  '<path d="M25 28 L35 19 L41 32 Z" fill="#3a1a10"/><path d="M75 28 L65 19 L59 32 Z" fill="#3a1a10"/>'
  '<path d="M16 38 Q50 18 84 38 Q86 66 50 88 Q14 66 16 38Z" fill="#f07a2a"/>'
  '<path d="M16 46 Q34 54 50 70 Q66 54 84 46 Q80 70 50 88 Q20 70 16 46Z" fill="#fff3e6"/>'
  + eyes(52,13,4) + '<ellipse cx="50" cy="72" rx="4.5" ry="3.3" fill="#1a1a1a"/>' + smile(77,4))
A['buho'] = ('Búho', bg('#3b2f6b','#1a1536') +
  '<path d="M22 26 L34 36 L26 40Z M78 26 L66 36 L74 40Z" fill="#7a4a2a"/>'
  '<path d="M20 50 Q20 26 50 26 Q80 26 80 50 L80 92 L20 92Z" fill="#9a6236"/>'
  '<path d="M30 76 Q50 66 70 76 L70 100 L30 100Z" fill="#e9c89a"/>'
  '<circle cx="37" cy="50" r="12" fill="#fff6e0"/><circle cx="63" cy="50" r="12" fill="#fff6e0"/>'
  '<circle cx="37" cy="51" r="6" fill="#1a1a1a"/><circle cx="63" cy="51" r="6" fill="#1a1a1a"/>'
  '<circle cx="39" cy="49" r="2" fill="#fff"/><circle cx="65" cy="49" r="2" fill="#fff"/>'
  '<path d="M46 60 L54 60 L50 68Z" fill="#f2a516"/>')
A['gato'] = ('Gato', bg('#f2b84b','#d9822b') +
  '<path d="M20 44 L22 14 L44 30Z M80 44 L78 14 L56 30Z" fill="#2a2a33"/>'
  '<path d="M25 36 L26 22 L37 31Z M75 36 L74 22 L63 31Z" fill="#ff9ab4"/>'
  '<ellipse cx="50" cy="56" rx="33" ry="29" fill="#2a2a33"/>'
  '<ellipse cx="38" cy="52" rx="6" ry="7" fill="#b8f06a"/><ellipse cx="62" cy="52" rx="6" ry="7" fill="#b8f06a"/>'
  '<ellipse cx="38" cy="52" rx="2" ry="5.5" fill="#111"/><ellipse cx="62" cy="52" rx="2" ry="5.5" fill="#111"/>'
  '<path d="M47 64 L53 64 L50 67.5Z" fill="#ff9ab4"/>'
  '<path d="M50 67.5 Q46 72 42 70 M50 67.5 Q54 72 58 70" fill="none" stroke="#bbb" stroke-width="1.8" stroke-linecap="round"/>'
  '<path d="M30 64 L14 62 M30 68 L15 71 M70 64 L86 62 M70 68 L85 71" stroke="#bbb" stroke-width="1.4" stroke-linecap="round"/>')
A['oso'] = ('Oso', bg('#7fb3d5','#3f6f99') +
  '<circle cx="26" cy="30" r="11" fill="#8a5a36"/><circle cx="74" cy="30" r="11" fill="#8a5a36"/>'
  '<circle cx="26" cy="30" r="5.5" fill="#c99467"/><circle cx="74" cy="30" r="5.5" fill="#c99467"/>'
  '<circle cx="50" cy="56" r="32" fill="#8a5a36"/>'
  '<ellipse cx="50" cy="68" rx="15" ry="12" fill="#e3c19c"/>'
  + eyes(52,13,3.8) + '<ellipse cx="50" cy="63" rx="5.5" ry="4" fill="#1a1a1a"/>' + smile(70,4) + blush(62,23))
A['panda'] = ('Panda', bg('#8fd694','#3c9a6a') +
  '<circle cx="25" cy="30" r="11" fill="#1d1d22"/><circle cx="75" cy="30" r="11" fill="#1d1d22"/>'
  '<circle cx="50" cy="56" r="32" fill="#fafafa"/>'
  '<ellipse cx="37" cy="53" rx="8" ry="10" transform="rotate(-25 37 53)" fill="#1d1d22"/>'
  '<ellipse cx="63" cy="53" rx="8" ry="10" transform="rotate(25 63 53)" fill="#1d1d22"/>'
  '<circle cx="38" cy="53" r="3.2" fill="#fff"/><circle cx="62" cy="53" r="3.2" fill="#fff"/>'
  '<circle cx="38.6" cy="53.4" r="1.8" fill="#111"/><circle cx="61.4" cy="53.4" r="1.8" fill="#111"/>'
  '<ellipse cx="50" cy="65" rx="4.5" ry="3.2" fill="#1d1d22"/>' + smile(70,4) + blush(66,22))
A['pinguino'] = ('Pingüino', bg('#ff8f70','#e0466a') +
  '<ellipse cx="50" cy="62" rx="36" ry="38" fill="#1f2430"/>'
  '<path d="M50 44 Q40 30 30 40 Q20 52 30 70 Q40 88 50 92 Q60 88 70 70 Q80 52 70 40 Q60 30 50 44Z" fill="#fafafa"/>'
  + eyes(54,11,4) + '<path d="M44 62 L56 62 L50 70Z" fill="#f7a823"/>' + blush(66,19))
A['rana'] = ('Rana', bg('#2c3e70','#141d3a') +
  '<circle cx="32" cy="36" r="13" fill="#5dbb63"/><circle cx="68" cy="36" r="13" fill="#5dbb63"/>'
  '<ellipse cx="50" cy="62" rx="38" ry="27" fill="#5dbb63"/>'
  '<circle cx="32" cy="36" r="8" fill="#fff"/><circle cx="68" cy="36" r="8" fill="#fff"/>'
  '<circle cx="33" cy="37" r="4.5" fill="#111"/><circle cx="67" cy="37" r="4.5" fill="#111"/>'
  '<path d="M28 64 Q50 82 72 64" fill="none" stroke="#1d5a2a" stroke-width="3" stroke-linecap="round"/>'
  + blush(62,28, op=.55))
A['conejo'] = ('Conejo', bg('#b69cf0','#6a4fc2') +
  '<ellipse cx="37" cy="24" rx="8" ry="22" fill="#f6f1ee"/><ellipse cx="63" cy="24" rx="8" ry="22" fill="#f6f1ee"/>'
  '<ellipse cx="37" cy="26" rx="4" ry="15" fill="#ffb3c8"/><ellipse cx="63" cy="26" rx="4" ry="15" fill="#ffb3c8"/>'
  '<circle cx="50" cy="62" r="28" fill="#f6f1ee"/>'
  + eyes(58,11,3.6) + '<path d="M47 66 L53 66 L50 69Z" fill="#ff8fb0"/>'
  '<path d="M50 69 Q47 73 44 72 M50 69 Q53 73 56 72" fill="none" stroke="#1a1a1a" stroke-width="2" stroke-linecap="round"/>' + blush(68,18))
# ---------- Personajes
A['robot'] = ('Robot', bg('#ffcf5c','#f0932b') +
  '<path d="M50 14 L50 24" stroke="#5a6372" stroke-width="3"/><circle cx="50" cy="12" r="4.5" fill="#ff5a5a"/>'
  '<rect x="18" y="24" width="64" height="58" rx="16" fill="#c9d1dc"/>'
  '<rect x="12" y="44" width="8" height="18" rx="3" fill="#8f99a8"/><rect x="80" y="44" width="8" height="18" rx="3" fill="#8f99a8"/>'
  '<rect x="26" y="34" width="48" height="28" rx="10" fill="#1d2633"/>'
  '<circle cx="39" cy="48" r="6" fill="#56e6ff"/><circle cx="61" cy="48" r="6" fill="#56e6ff"/>'
  '<rect x="34" y="68" width="32" height="6" rx="3" fill="#5a6372"/>'
  '<path d="M40 68 V74 M46 68 V74 M52 68 V74 M58 68 V74" stroke="#c9d1dc" stroke-width="1.6"/>')
A['alien'] = ('Alien', bg('#3a1f5c','#120a24') +
  '<circle cx="18" cy="20" r="1.2" fill="#fff"/><circle cx="84" cy="28" r="1.5" fill="#fff"/><circle cx="76" cy="86" r="1" fill="#fff"/><circle cx="14" cy="74" r="1.3" fill="#fff"/>'
  '<path d="M50 16 Q86 16 84 50 Q82 78 50 90 Q18 78 16 50 Q14 16 50 16Z" fill="#8ee06a"/>'
  '<path d="M26 48 Q30 36 44 46 Q46 60 34 62 Q24 60 26 48Z" fill="#111"/>'
  '<path d="M74 48 Q70 36 56 46 Q54 60 66 62 Q76 60 74 48Z" fill="#111"/>'
  '<ellipse cx="33" cy="49" rx="3" ry="2" fill="#fff" opacity=".8"/><ellipse cx="61" cy="49" rx="3" ry="2" fill="#fff" opacity=".8"/>'
  + smile(74,5,sw=2.4))
A['fantasma'] = ('Fantasma', bg('#4a5b8c','#1b2340') +
  '<path d="M22 54 Q22 18 50 18 Q78 18 78 54 L78 88 Q71 82 64 88 Q57 94 50 88 Q43 82 36 88 Q29 94 22 88Z" fill="#f4f4fb"/>'
  '<ellipse cx="40" cy="48" rx="5" ry="7" fill="#1a1a1a"/><ellipse cx="60" cy="48" rx="5" ry="7" fill="#1a1a1a"/>'
  '<ellipse cx="50" cy="64" rx="5" ry="6" fill="#1a1a1a"/>' + blush(58,19))
A['vampiro'] = ('Vampiro', bg('#8c1f3a','#3a0a18') +
  '<path d="M10 100 L22 66 L50 82 L78 66 L90 100Z" fill="#1a1a1f"/><path d="M22 66 L50 82 L78 66 L70 92 L50 86 L30 92Z" fill="#d1243f"/>'
  '<ellipse cx="50" cy="52" rx="24" ry="28" fill="#e9e3f2"/>'
  '<path d="M24 46 Q24 20 50 20 Q76 20 76 46 Q66 32 50 42 Q34 32 24 46Z" fill="#1a1a1f"/>'
  + eyes(54,10,3.6,col='#8c1f3a') +
  '<path d="M42 66 Q50 71 58 66" fill="none" stroke="#1a1a1a" stroke-width="2.4" stroke-linecap="round"/>'
  '<path d="M44.5 67.5 L46 72 L47.5 68.3Z M55.5 67.5 L54 72 L52.5 68.3Z" fill="#fff"/>')
A['astronauta'] = ('Astronauta', bg('#0f2b55','#06101f') +
  '<circle cx="80" cy="22" r="7" fill="#ffd36b"/><circle cx="16" cy="30" r="1.2" fill="#fff"/><circle cx="26" cy="14" r="1" fill="#fff"/>'
  '<rect x="24" y="78" width="52" height="26" rx="12" fill="#e9eef5"/>'
  '<circle cx="50" cy="50" r="32" fill="#f4f7fb"/><circle cx="50" cy="50" r="32" fill="none" stroke="#c4cdd9" stroke-width="2"/>'
  '<rect x="26" y="34" width="48" height="34" rx="17" fill="#1b2a44"/>'
  '<path d="M33 44 Q38 38 46 39" fill="none" stroke="#7fd3ff" stroke-width="3" stroke-linecap="round" opacity=".8"/>'
  '<circle cx="62" cy="58" r="3" fill="#ff8f70" opacity=".8"/>')
A['ninja'] = ('Ninja', bg('#e0e0e0','#9da3ad') +
  '<circle cx="50" cy="54" r="32" fill="#22252c"/>'
  '<path d="M76 40 L94 30 L90 42Z M76 44 L96 46 L88 52Z" fill="#e23b3b"/>'
  '<rect x="18" y="38" width="64" height="7" fill="#e23b3b"/>'
  '<rect x="24" y="48" width="52" height="16" rx="8" fill="#f2c9a0"/>'
  '<path d="M33 57 Q38 52 43 56 M57 56 Q62 52 67 57" fill="none" stroke="#1a1a1a" stroke-width="3" stroke-linecap="round"/>')
A['pirata'] = ('Pirata', bg('#2fb3c4','#13707f') +
  '<circle cx="50" cy="58" r="28" fill="#f2c39a"/>'
  '<path d="M20 48 Q22 22 50 22 Q78 22 80 48Z" fill="#d93b3b"/>'
  '<circle cx="34" cy="34" r="2.4" fill="#fff"/><circle cx="50" cy="30" r="2.4" fill="#fff"/><circle cx="66" cy="34" r="2.4" fill="#fff"/>'
  '<path d="M80 46 L92 52 L86 58Z" fill="#d93b3b"/>'
  '<path d="M24 50 L76 42" stroke="#1a1a1a" stroke-width="2"/>'
  '<ellipse cx="62" cy="55" rx="7" ry="6" fill="#1a1a1a"/>'
  '<circle cx="38" cy="56" r="3.6" fill="#1a1a1a"/><circle cx="39.3" cy="54.8" r="1.1" fill="#fff"/>'
  '<path d="M30 70 Q50 92 70 70 Q60 78 50 76 Q40 78 30 70Z" fill="#5a3420"/>' + smile(70,5))
A['mago'] = ('Mago', bg('#1c2b5c','#0b1230') +
  '<path d="M50 4 L74 46 L26 46Z" fill="#6a3fd0"/><path d="M14 46 Q50 36 86 46 Q50 54 14 46Z" fill="#5230a8"/>'
  '<path d="M46 22 l1.6 3.4 3.6.4-2.7 2.4.8 3.6-3.3-1.9-3.3 1.9.8-3.6-2.7-2.4 3.6-.4Z" fill="#ffd36b"/>'
  '<circle cx="58" cy="34" r="2" fill="#ffd36b"/>'
  '<ellipse cx="50" cy="58" rx="18" ry="12" fill="#f2c9a0"/>'
  '<path d="M30 60 Q30 96 50 98 Q70 96 70 60 Q62 70 50 68 Q38 70 30 60Z" fill="#eef0f5"/>'
  '<path d="M40 52 L46 52 M54 52 L60 52" stroke="#eef0f5" stroke-width="3" stroke-linecap="round"/>'
  + eyes(57,8,3))
# ---------- Botana
def face(y=60, dx=9, r=3.2):
    return eyes(y,dx,r) + smile(y+7,4) + blush(y+5,15)
A['palomitas'] = ('Palomitas', bg('#3a2a6b','#191233') +
  '<circle cx="34" cy="36" r="11" fill="#fff4d6"/><circle cx="50" cy="28" r="12" fill="#fff8e6"/><circle cx="66" cy="36" r="11" fill="#fff4d6"/>'
  '<circle cx="42" cy="40" r="9" fill="#ffe9a8"/><circle cx="58" cy="40" r="9" fill="#ffe9a8"/>'
  '<path d="M24 44 L76 44 L70 92 L30 92Z" fill="#fff"/>'
  '<path d="M33 44 L41 44 L40 92 L35 92Z M51 44 L59 44 L58 92 L53 92Z" fill="#e33b45"/>'
  '<path d="M24 44 L33 44 L35 92 L30 92Z M68 44 L76 44 L70 92 L65 92Z" fill="#e33b45"/>' + face(64,8,3))
A['refresco'] = ('Refresco', bg('#ff6f61','#c63a54') +
  '<path d="M56 6 L62 6 L58 30 L52 30Z" fill="#ffffff"/>'
  '<rect x="26" y="26" width="48" height="10" rx="5" fill="#f0f0f0"/>'
  '<path d="M28 36 L72 36 L66 94 L34 94Z" fill="#2c7be5"/>'
  '<rect x="31" y="52" width="38" height="20" rx="4" fill="#fff" opacity=".92"/>' + face(60,8,2.8))
A['dona'] = ('Dona', bg('#6ad1c9','#2a8f9b') +
  '<circle cx="50" cy="52" r="34" fill="#d9944f"/>'
  '<path d="M20 50 Q18 22 50 20 Q82 22 80 50 Q84 62 74 60 Q70 70 62 64 Q54 74 46 66 Q36 74 32 62 Q20 66 20 50Z" fill="#ff86b6"/>'
  '<circle cx="50" cy="50" r="9" fill="#2a8f9b"/>'
  '<path d="M32 32 l4 2 M64 30 l3 3 M70 44 l4 0 M28 46 l3 -3 M44 26 l3 -2 M58 62 l2 3" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>'
  '<path d="M38 36 l2 3 M62 40 l3 -2" stroke="#ffe066" stroke-width="2.4" stroke-linecap="round"/>'
  + eyes(72,9,2.8) + smile(78,3.5) )
A['helado'] = ('Helado', bg('#ffd1dc','#f28aa8') +
  '<path d="M34 58 L66 58 L50 96Z" fill="#e3a55a"/>'
  '<path d="M38 64 L58 84 M62 64 L44 84 M42 58 L60 76 M58 58 L42 76" stroke="#c4843d" stroke-width="1.6"/>'
  '<circle cx="50" cy="40" r="22" fill="#fff5e9"/>'
  '<path d="M28 46 Q34 62 40 54 Q46 64 52 56 Q58 64 64 54 Q70 62 72 46Z" fill="#fff5e9"/>'
  '<circle cx="50" cy="16" r="5" fill="#e3263f"/><path d="M50 12 Q54 4 60 6" fill="none" stroke="#2f7d32" stroke-width="2"/>'
  + eyes(42,8,3) + smile(49,3.5) + blush(48,14))
A['pizza'] = ('Pizza', bg('#2b4a3a','#132219') +
  '<path d="M14 22 Q50 8 86 22 L50 94Z" fill="#ffcc4d"/>'
  '<path d="M14 22 Q50 8 86 22 L83 30 Q50 16 17 30Z" fill="#d9883a"/>'
  '<circle cx="36" cy="40" r="6" fill="#d9363e"/><circle cx="64" cy="38" r="6" fill="#d9363e"/><circle cx="52" cy="72" r="5" fill="#d9363e"/>'
  + eyes(50,8,3) + smile(57,3.5) + blush(56,14))
A['taco'] = ('Taco', bg('#7b4bd1','#3b1f7a') +
  '<path d="M12 74 Q12 30 50 30 Q88 30 88 74Z" fill="#f2b84b"/>'
  '<path d="M18 52 Q22 40 30 44 Q34 34 42 40 Q48 32 56 40 Q64 34 68 44 Q78 40 82 52 L80 56 L20 56Z" fill="#5cc05c"/>'
  '<circle cx="34" cy="50" r="4" fill="#e33b45"/><circle cx="60" cy="48" r="4" fill="#e33b45"/>'
  '<path d="M12 74 Q12 30 50 30 Q88 30 88 74" fill="none" stroke="#d99a2b" stroke-width="3"/>'
  + eyes(64,9,3) + smile(70,3.5) + blush(69,16))
A['elote'] = ('Elote', bg('#f06a4f','#b73a2a') +
  '<path d="M26 88 Q18 60 38 50 L44 92Z M74 88 Q82 60 62 50 L56 92Z" fill="#6cc04a"/>'
  '<rect x="34" y="12" width="32" height="76" rx="16" fill="#ffd54a"/>'
  '<path d="M40 22 h20 M38 32 h24 M38 42 h24 M38 70 h24 M40 80 h20" stroke="#f2b632" stroke-width="2"/>'
  '<path d="M44 12 v76 M56 12 v76" stroke="#f2b632" stroke-width="1.5"/>'
  + eyes(52,7,3) + smile(59,3.5) + blush(58,12))
A['concha'] = ('Concha', bg('#89c2f5','#3c7fc4') +
  '<ellipse cx="50" cy="66" rx="36" ry="20" fill="#e8a65c"/>'
  '<path d="M14 62 Q14 26 50 26 Q86 26 86 62 Q50 72 14 62Z" fill="#ffd9e6"/>'
  '<path d="M28 34 Q34 48 24 58 M40 28 Q46 44 38 62 M60 28 Q54 44 62 62 M72 34 Q66 48 76 58 M30 44 Q50 38 70 44 M24 54 Q50 46 76 54" fill="none" stroke="#f0b5c8" stroke-width="2"/>'
  + eyes(74,9,3) + smile(80,3.5))
# ---------- Kinora
for key, name, a, b, c in [
    ('k-hueso','Kinora hueso','#F0EBE5','#d6cfc6','#1A1A1A'),
    ('k-noche','Kinora noche','#2a2a30','#0a0a0c','#F0EBE5'),
    ('k-oceano','Kinora océano','#4f8cff','#1d3a9e','#ffffff'),
    ('k-atardecer','Kinora atardecer','#ffb36b','#e0466a','#ffffff'),
    ('k-aurora','Kinora aurora','#5ee0b4','#3b5bd9','#ffffff'),
    ('k-ciruela','Kinora ciruela','#c26bff','#5a1f8c','#ffffff'),
]:
    A[key] = (name, bg(a,b) + K.format(c=c))

ROWS = [
  ('Criaturas', ['zorro','buho','gato','oso','panda','pinguino','rana','conejo']),
  ('Personajes', ['robot','alien','fantasma','vampiro','astronauta','ninja','pirata','mago']),
  ('Botana', ['palomitas','refresco','dona','helado','pizza','taco','elote','concha']),
  ('Kinora', ['k-hueso','k-noche','k-oceano','k-atardecer','k-aurora','k-ciruela']),
]
def svg(key, size=None, uid=None):
    name, body = A[key]
    uid = uid or key
    body = body.replace('id="g"', f'id="g-{uid}"').replace('url(#g)', f'url(#g-{uid})')
    sz = f' width="{size}" height="{size}"' if size else ''
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"{sz}><clipPath id="c-{uid}"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#c-{uid})">{body}</g></svg>'
if __name__ == '__main__':
    html = ['<html><body style="background:#111;color:#fff;font:14px sans-serif;margin:20px">']
    for title, keys in ROWS:
        html.append(f'<h3>{title}</h3><div style="display:flex;gap:14px">')
        for k in keys:
            html.append(f'<div style="text-align:center">{svg(k,110)}<div>{A[k][0]}</div></div>')
        html.append('</div>')
    open('preview.html','w').write(''.join(html))
    json.dump({'rows': ROWS, 'svg': {k: svg(k) for k in A}, 'names': {k: A[k][0] for k in A}}, open('catalog.json','w'), ensure_ascii=False)
