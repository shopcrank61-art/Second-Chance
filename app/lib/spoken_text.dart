const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];

String _number(int n) {
  if (n < 20) return _ones[n];
  if (n < 100) return _tens[n ~/ 10] + (n % 10 == 0 ? '' : '-${_ones[n % 10]}');
  final (size, name) = n < 1000 ? (100, 'hundred') : (n < 1000000 ? (1000, 'thousand') : (1000000, 'million'));
  return '${_number(n ~/ size)} $name${n % size == 0 ? '' : ' ${_number(n % size)}'}';
}

String _digits(String group) => group.split('').map((d) => _ones[int.parse(d)]).join(' ');

/// The words to say for what is written: hotline numbers digit by digit,
/// other numbers and money in words, and no marks that belong on a screen.
String spokenText(String written) => written
    .replaceAll(RegExp(r'[*_#`~]|[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]', unicode: true), '')
    .replaceAllMapped(RegExp(r'\b(?:1-)?\d{3}-\d{3}-\d{4}\b'), (m) => m[0]!.split('-').map(_digits).join(', '))
    .replaceAllMapped(RegExp(r'\b(988|911)\b'), (m) => m[0]!.split('').map(_digits).join(', '))
    .replaceAllMapped(RegExp(r'\b(\d{1,2}):(\d{2})\b'),
        (m) => '${_number(int.parse(m[1]!))}${m[2] == '00' ? '' : ' ${m[2]![0] == '0' ? 'oh ' : ''}${_number(int.parse(m[2]!))}'}')
    .replaceAllMapped(RegExp(r'\$(\d{1,3}(?:,\d{3})+|\d{1,8})\b(?!\.\d)'), (m) => '${m[1]} dollars')
    .replaceAllMapped(RegExp(r'(?<![\d.,])(\d{1,3}(?:,\d{3})+|\d{1,8})(?![\d]|[.,]\d)\b'),
        (m) => _number(int.parse(m[1]!.replaceAll(',', ''))))
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
