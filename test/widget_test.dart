import 'package:flutter_test/flutter_test.dart';
import 'package:inspecao_predial/report/texto_pdf.dart';

void main() {
  test('texto do PDF mantém acentos e troca caracteres fora do Latin-1', () {
    expect(textoPdf('Infiltração — “parede”'), 'Infiltração - "parede"');
  });
}
