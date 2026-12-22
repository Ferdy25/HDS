// Stable font IDs refer to bundled, redistributable typefaces on all clients.
// Existing documents can still contain older device-dependent names.
const bookFonts = <String, String>{
  'Sans (Liberation)': 'HdsSans',
  'Serif (Times-style)': 'HdsSerif',
  'Mono (Courier-style)': 'HdsMono',
  'Open Sans': 'HdsModern',
  'Book Serif': 'HdsBook',
  'Handwriting (Caveat)': 'HdsHand',
  'Condensed': 'HdsCondensed',
  'Light': 'HdsLight',
};
const _legacyFonts = <String, String>{
  'Sans': 'HdsSans',
  'sans-serif': 'HdsSans',
  'Arial': 'HdsSans',
  'Serif': 'HdsSerif',
  'serif': 'HdsSerif',
  'Times New Roman': 'HdsSerif',
  'Courier New': 'HdsMono',
  'Mono': 'HdsMono',
  'monospace': 'HdsMono',
  'Roboto': 'HdsModern',
  'Verdana': 'HdsModern',
  'Trebuchet': 'HdsModern',
  'Trebuchet MS': 'HdsModern',
  'Georgia': 'HdsBook',
  'Cursive': 'HdsHand',
  'cursive': 'HdsHand',
  'sans-serif-condensed': 'HdsCondensed',
  'sans-serif-light': 'HdsLight',
};
String journalFont(Object? value) {
  if (bookFonts.containsValue(value)) return value! as String;
  return bookFonts[value] ?? _legacyFonts[value] ?? 'HdsSans';
}
