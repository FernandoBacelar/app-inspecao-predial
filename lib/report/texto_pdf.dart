/// A fonte padrão do PDF (Helvetica) só aceita caracteres Latin-1.
/// Acentos do português estão todos lá; aspas "curvas", travessões etc.
/// vindos do teclado/ditado são trocados pelo equivalente simples.
String textoPdf(String s) {
  const troca = {
    '‘': "'", '’': "'", '‚': "'", '“': '"', '”': '"',
    '„': '"', '–': '-', '—': '-', '…': '...', '•': '-',
    ' ': ' ', '−': '-',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (troca.containsKey(c)) {
      b.write(troca[c]);
    } else if (r == 10 || (r >= 32 && r <= 126) || (r >= 160 && r <= 255)) {
      b.write(c);
    }
  }
  return b.toString();
}
