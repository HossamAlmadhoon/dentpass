// The clinic illustration: one 400 x 300 scene split into layers that share the same frame,
// so the welcome screen can bring them in one by one and they line up exactly.
// Also composes the four kind pictures from the same pieces.
// Run: node clinic.js <out dir>   (needs @resvg/resvg-js)
const fs = require('fs');
const path = require('path');
const { Resvg } = require('@resvg/resvg-js');

const C = {
  // DentPass "Clinic": cool white room, navy chair, warm lamp, aqua scrubs
  wall: '#EAF0F4', floor: '#DFE7ED', line: '#D3DDE5', metal: '#C3CED8', metalDark: '#A9B7C4',
  glove: '#2C4A70', gloveLight: '#46668F', gloveDark: '#1E3A5C',
  lamp: '#FFD166', lampSoft: '#FFE39A', screen: '#1E3A5C',
  scrub: '#2EB3A6', scrubDark: '#1C7C6F', scrubLight: '#E4F6F3',
  skinA: '#C68A63', skinB: '#D9A17C', hair: '#2B2140', shoe: '#1E2A36',
  hijab: '#F2A7A0', hijabDark: '#E08C84', lilac: '#7FA7D9', trousers: '#3A4A5C', sky: '#DCEBFA',
};

const tooth = 'M7 3c-2.5 0-4 2-4 4.5 0 3 1.2 4.2 1.8 7.5.5 3 1 6 2.7 6 1.6 0 1.6-4 2.5-6.3.4-1 .8-1.4 2-1.4s1.6.4 2 1.4c.9 2.3.9 6.3 2.5 6.3 1.7 0 2.2-3 2.7-6 .6-3.3 1.8-4.5 1.8-7.5C21 5 19.5 3 17 3c-2 0-3 1-5 1S9 3 7 3z';

const layers = {
  room: `
    <defs><clipPath id="wallclip"><rect x="14" y="18" width="372" height="236" rx="30"/></clipPath></defs>
    <rect x="14" y="18" width="372" height="236" rx="30" fill="${C.wall}"/>
    <g clip-path="url(#wallclip)"><rect x="0" y="214" width="400" height="60" fill="${C.floor}"/></g>
    <rect x="232" y="40" width="70" height="70" rx="12" fill="${C.sky}"/>
    <circle cx="287" cy="57" r="7" fill="${C.lampSoft}"/>
    <path d="M244 92 q6-8 14-4 q6-6 13 0 q6 0 6 6 h-33z" fill="#FFFFFF" opacity=".9"/>
    <path d="M267 40 V110 M232 75 H302" stroke="#FFFFFF" stroke-width="4"/>
    <rect x="232" y="40" width="70" height="70" rx="12" fill="none" stroke="#FFFFFF" stroke-width="4"/>
    <rect x="320" y="46" width="44" height="34" rx="5" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
    <path d="${tooth}" transform="translate(333 51) scale(.75)" fill="none" stroke="${C.glove}" stroke-width="2"/>
    <path d="M327 74 H357" stroke="${C.line}" stroke-width="2" stroke-linecap="round"/>
  `,
  monitor: `
    <path d="M14 80 H28" stroke="${C.metal}" stroke-width="5" stroke-linecap="round"/>
    <rect x="26" y="52" width="74" height="52" rx="9" fill="${C.screen}"/>
    <rect x="31" y="57" width="64" height="42" rx="5" fill="#2D4A6B"/>
    <path d="${tooth}" transform="translate(47 60) scale(1.45)" fill="#FFFFFF" opacity=".88"/>
    <path d="M59 72 l2 6 2-4" stroke="${C.screen}" stroke-width="1.6" fill="none" stroke-linecap="round" opacity=".6"/>
    <circle cx="90" cy="62" r="2.6" fill="${C.scrub}"/>
  `,
  chair: `
    <ellipse cx="208" cy="248" rx="104" ry="7" fill="#D5DFE7"/>
    <rect x="156" y="236" width="104" height="10" rx="5" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
    <rect x="197" y="186" width="22" height="52" rx="5" fill="#E6EDF2"/>
    <rect x="197" y="186" width="7" height="52" rx="3" fill="#FFFFFF" opacity=".8"/>
    <rect x="186" y="180" width="44" height="12" rx="6" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
    <rect x="258" y="187" width="52" height="18" rx="9" transform="rotate(28 284 196)" fill="${C.glove}"/>
    <rect x="258" y="187" width="52" height="6" rx="3" transform="rotate(28 284 196)" fill="${C.gloveLight}"/>
    <rect x="146" y="168" width="122" height="22" rx="11" fill="${C.glove}"/>
    <rect x="152" y="168" width="110" height="7" rx="3.5" fill="${C.gloveLight}"/>
    <rect x="100" y="148" width="58" height="25" rx="12.5" transform="rotate(42 129 160)" fill="${C.glove}"/>
    <rect x="100" y="148" width="58" height="8" rx="4" transform="rotate(42 129 160)" fill="${C.gloveLight}"/>
    <path d="M110 140 L101 132" stroke="${C.metal}" stroke-width="5" stroke-linecap="round"/>
    <rect x="82" y="117" width="30" height="22" rx="11" transform="rotate(42 97 128)" fill="${C.gloveDark}"/>
    <rect x="82" y="117" width="30" height="7" rx="3.5" transform="rotate(42 97 128)" fill="${C.glove}"/>
    <path d="M222 168 V158" stroke="${C.metal}" stroke-width="4" stroke-linecap="round"/>
    <rect x="204" y="152" width="46" height="8" rx="4" fill="${C.gloveDark}"/>
  `,
  light: `
    <defs>
      <linearGradient id="beam" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="${C.lampSoft}" stop-opacity=".85"/>
        <stop offset="1" stop-color="${C.lampSoft}" stop-opacity="0"/>
      </linearGradient>
      <radialGradient id="glow" cx=".5" cy=".5" r=".5">
        <stop offset="0" stop-color="${C.lampSoft}" stop-opacity=".9"/>
        <stop offset="1" stop-color="${C.lampSoft}" stop-opacity="0"/>
      </radialGradient>
    </defs>
    <path d="M128 104 L152 108 L136 176 L72 154 Z" fill="url(#beam)"/>
    <circle cx="110" cy="140" r="34" fill="url(#glow)" opacity=".7"/>
  `,
  lamp: `
    <rect x="190" y="14" width="20" height="9" rx="4" fill="${C.metal}"/>
    <path d="M200 22 V44 L152 82" stroke="${C.metal}" stroke-width="5" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
    <circle cx="200" cy="44" r="5.5" fill="${C.metalDark}"/>
    <circle cx="152" cy="82" r="5.5" fill="${C.metalDark}"/>
    <g transform="rotate(-24 140 94)">
      <rect x="116" y="84" width="48" height="18" rx="9" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
      <rect x="123" y="98" width="34" height="7" rx="3.5" fill="${C.lamp}"/>
    </g>
  `,
  tray: `
    <path d="M318 186 V242 M302 245 H334" stroke="${C.metal}" stroke-width="4.5" stroke-linecap="round"/>
    <g transform="translate(-4 40)">
      <rect x="292" y="140" width="60" height="9" rx="4.5" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
      <path d="M299 139 L315 134" stroke="#97A6B3" stroke-width="2.6" stroke-linecap="round"/>
      <circle cx="318" cy="133" r="3.4" fill="none" stroke="#97A6B3" stroke-width="2"/>
      <path d="M323 139 L337 132" stroke="#97A6B3" stroke-width="2.6" stroke-linecap="round"/>
      <rect x="339" y="129" width="9" height="10" rx="2" fill="${C.lamp}"/>
    </g>
  `,
  dentist: `
    <ellipse cx="343" cy="246" rx="9" ry="4" fill="${C.shoe}"/>
    <ellipse cx="363" cy="246" rx="9" ry="4" fill="${C.shoe}"/>
    <rect x="336" y="190" width="13" height="55" rx="6" fill="${C.scrubDark}"/>
    <rect x="356" y="190" width="13" height="55" rx="6" fill="${C.scrubDark}"/>
    <path d="M330 198 L334 152 Q336 138 352 136 Q368 138 370 152 L374 198 Z" fill="${C.scrub}"/>
    <path d="M362 140 Q369 144 370 152 L374 198 L362 198 Z" fill="${C.scrubDark}" opacity=".25"/>
    <path d="M345 137 L352 149 L359 137 Z" fill="${C.scrubLight}"/>
    <path d="M336 146 L322 168 L309 160" stroke="${C.scrub}" stroke-width="10" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
    <circle cx="307" cy="158" r="5" fill="${C.skinA}"/>
    <path d="M304 155 L295 147" stroke="#97A6B3" stroke-width="2" stroke-linecap="round"/>
    <circle cx="293" cy="145" r="3.4" fill="#FFFFFF" stroke="#97A6B3" stroke-width="1.6"/>
    <path d="M368 146 L374 178" stroke="${C.scrub}" stroke-width="10" stroke-linecap="round"/>
    <circle cx="375" cy="181" r="5" fill="${C.skinA}"/>
    <rect x="347" y="125" width="10" height="12" rx="3" fill="${C.skinA}"/>
    <circle cx="352" cy="117" r="14" fill="${C.skinA}"/>
    <path d="M337.5 115 Q338 99 352 99 Q366 99 366.5 115 Z" fill="${C.scrub}"/>
    <path d="M337.5 115 H366.5" stroke="${C.scrubDark}" stroke-width="1.5" opacity=".5"/>
    <rect x="341" y="118" width="22" height="12" rx="5" fill="#D7ECFF"/>
    <path d="M341 121 L338 118 M363 121 L366 118" stroke="#D7ECFF" stroke-width="1.5"/>
    <circle cx="347" cy="113" r="1.7" fill="${C.hair}"/>
    <circle cx="357" cy="113" r="1.7" fill="${C.hair}"/>
  `,
  student: `
    <ellipse cx="44" cy="246" rx="8" ry="4" fill="${C.shoe}"/>
    <ellipse cx="62" cy="246" rx="8" ry="4" fill="${C.shoe}"/>
    <rect x="38" y="194" width="12" height="51" rx="6" fill="${C.trousers}"/>
    <rect x="55" y="194" width="12" height="51" rx="6" fill="${C.trousers}"/>
    <path d="M30 206 L34 154 Q36 140 52 138 Q68 140 70 154 L74 206 Z" fill="#FFFFFF" stroke="${C.line}" stroke-width="1.5"/>
    <path d="M46 141 L52 172 L58 141 Z" fill="${C.lilac}"/>
    <path d="M47 140 L52 160 L44 150 Z M57 140 L52 160 L60 150 Z" fill="#F3F6F9"/>
    <path d="M36 150 L42 170 M68 150 L62 170" stroke="${C.line}" stroke-width="12" stroke-linecap="round"/>
    <path d="M36 150 L42 170 M68 150 L62 170" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round"/>
    <rect x="38" y="158" width="28" height="20" rx="3" transform="rotate(-6 52 168)" fill="${C.lamp}"/>
    <path d="M44 164 H60 M44 169 H56" transform="rotate(-6 52 168)" stroke="#FFFFFF" stroke-width="1.6" stroke-linecap="round" opacity=".9"/>
    <circle cx="43" cy="174" r="4.5" fill="${C.skinB}"/>
    <circle cx="61" cy="173" r="4.5" fill="${C.skinB}"/>
    <path d="M35 142 Q33 103 52 101 Q71 103 69 142 Q61 148 52 148 Q43 148 35 142 Z" fill="${C.hijab}"/>
    <path d="M61 146 Q68 144 69 140 L69 142 Q61 148 52 148 Z" fill="${C.hijabDark}"/>
    <ellipse cx="52" cy="121" rx="10" ry="12" fill="${C.skinB}"/>
    <circle cx="48" cy="119" r="1.5" fill="${C.hair}"/>
    <circle cx="56" cy="119" r="1.5" fill="${C.hair}"/>
    <path d="M49 126 Q52 128.5 55 126" stroke="${C.hair}" stroke-width="1.3" fill="none" stroke-linecap="round"/>
  `,
};

const svg = (body, vb) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vb}">${body}</svg>`;
const out = process.argv[2] || '.';
fs.mkdirSync(out, { recursive: true });
const write = (name, body, vb, width) => {
  fs.writeFileSync(path.join(out, name + '.svg'), svg(body, vb));
  const r = new Resvg(svg(body, vb), { fitTo: { mode: 'width', value: width }, background: 'rgba(0,0,0,0)' });
  fs.writeFileSync(path.join(out, name + '.png'), r.render().asPng());
};

// The welcome scene, one file per layer, all on the same 400 x 300 frame
for (const [name, body] of Object.entries(layers)) write('clinic_' + name, body, '0 0 400 266', 1000);
// Whole scene, for checking
write('clinic_all', ['room', 'monitor', 'chair', 'light', 'lamp', 'student', 'dentist', 'tray'].map((n) => layers[n]).join(''), '0 0 400 266', 1200);

// The welcome screen's calmer version: just the room, the chair, its lamp and light, the tray
// and the dentist, framed a little tighter
const calmRoom = `
  <defs><clipPath id="calmclip"><rect x="72" y="18" width="314" height="236" rx="30"/></clipPath></defs>
  <rect x="72" y="18" width="314" height="236" rx="30" fill="${C.wall}"/>
  <g clip-path="url(#calmclip)"><rect x="0" y="214" width="400" height="60" fill="${C.floor}"/></g>
`;
write('welcome_room', calmRoom, '60 0 340 266', 1000);
for (const name of ['chair', 'light', 'lamp', 'tray', 'dentist']) write('welcome_' + name, layers[name], '60 0 340 266', 1000);

// One picture for each kind of slot, built from the same pieces
const L = layers;
write('kind_rent', L.chair + L.light + L.lamp, '64 8 260 252', 640);
write('kind_observe', L.monitor.replace(/translate\(47 60\)/, 'translate(47 60)') && (L.chair + L.light + L.lamp + L.dentist + L.tray), '64 8 330 252', 720);
write('kind_course', L.monitor + L.student, '8 46 100 210', 420);
write('kind_cover', L.tray + L.dentist, '282 92 108 162', 420);
