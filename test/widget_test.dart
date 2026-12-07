import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inspecao_predial/db.dart';
import 'package:inspecao_predial/report/pdf_relatorio.dart';
import 'package:inspecao_predial/report/texto_pdf.dart';

// PNG 1x1 para simular uma foto
const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

void main() {
  test('texto do PDF mantém acentos e troca caracteres fora do Latin-1', () {
    expect(textoPdf('Infiltração — “parede”'), 'Infiltração - "parede"');
  });

  test('relatório inclui as fotos nas fichas', () async {
    final dir = await Directory.systemTemp.createTemp('insp');
    final foto = File('${dir.path}/FOTO_0001.png')..writeAsBytesSync(base64Decode(_png));
    final agora = DateTime(2026, 12, 6);
    final item = Item(
      id: 1,
      ambienteId: 1,
      descricao: 'Fissura na parede',
      parede: true,
      recomendacao: 'Tratar a fissura e pintar.',
      criticidade: 'Média',
      prazo: '3 meses',
      criadoEm: agora,
      fotos: [Foto(id: 1, itemId: 1, numero: 1, caminho: foto.path, criadoEm: agora)],
    );
    final bytes = await montarPdf('Casa Dunas', [
      RelArea('Teste', agora, [RelAmbiente('Sala', false, [item])]),
    ]);
    final txt = latin1.decode(bytes);
    // a foto precisa estar desenhada no PDF
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(txt), isTrue, reason: 'foto ausente no PDF');
    await dir.delete(recursive: true);
  });
}
