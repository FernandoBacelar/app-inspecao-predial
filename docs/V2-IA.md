# Inspeção IA (v2, experimental)

Segundo app, separado da v1 (Inspeção Predial 1.0.x, que continua na branch `main`).

- Branch própria; nunca é mesclada na `main`. Correções da v1 podem vir da `main` para cá.
- Workflow `build-v2.yml`: gera APK e zip Windows como **pré-release** `v2.0.N` (não vira o "latest" da v1).
- Android: `br.eng.fernandobacelar.inspecao_predial_ia`, nome "Inspeção IA", ícone roxo. Instala ao lado da v1.
- Windows: dados em `Documentos\Inspecao Predial IA`.
- Google Drive: pasta "Inspeção Predial IA" (a v1 usa "Inspeção Predial"). Desconectar na v2 não revoga o login da v1.
- IA: Google Gemini (REST), plano GRATUITO do AI Studio (escolha do Fernando; a assinatura Google AI Pro não vale para a API). Chave digitada no app, guardada em ia.json na pasta de dados (não sincroniza). Tela: ícone de estrela na tela de obras, com aviso de que no plano gratuito o Google pode usar as fotos.
- Etapa 3 (analisar foto): botão "Sugerir com IA" na tela da patologia (lib/ia/analise.dart). Envia até 3 fotos + ditado, pede JSON com formato fixo (descrição, Piso/Parede/Teto, recomendação, criticidade, prazo, observação) e usa as últimas patologias completas como exemplo de estilo. Sugestões aparecem num painel roxo; só entram no item ao tocar "Usar"/"Usar tudo". Fila offline em ia_fila.json (lib/ia/fila.dart): roda ao abrir/voltar ao app e a cada 3 min; erros 5xx são repetidos sozinhos (3 tentativas), sem internet/limite ficam na fila.
- Etapa 4 (passar a limpo): botão "Passar a limpo com IA" abaixo da descrição e da recomendação (lib/ia/textos.dart › passarALimpo); mostra antes/depois e só troca ao tocar "Usar o novo".
- Etapa 5 (revisão): tela "Revisar com IA" (lib/screens/revisao_ia.dart), aberta pelo ícone ✨ da tela da obra, pelo menu da área ou pelo botão "Completar com IA" no aviso de pendências do relatório. Completa pendências em lote (pela fila, só preenche o que está vazio) e lista avisos de incoerência (revisarCoerencia).
- Etapa 6: parecer da área (coluna areas.parecer, banco v3, sincronizado) — menu da área › "Parecer da área", escrito à mão ou com IA; sai no PDF como CONCLUSÃO abaixo do quadro resumo. Biblioteca que aprende (biblioteca_ia.json, só no aparelho): guarda a versão final dos itens em que a IA ajudou e usa os mais parecidos como exemplo; tela em Inteligência artificial › Biblioteca da IA.
- Etapa 7: Sincronia › "Importar cópia da v1": lê (só leitura) a pasta "Inspeção Predial" da v1 no Drive, junta pelos uuids, copia as fotos e sincroniza na pasta da v2.
- Navegação Anterior/Próxima na patologia (também na v1): troca de item dentro da mesma tela; no último, "Nova patologia".
- IA em lote: no ambiente, "IA em várias fotos" (lib/screens/ia_lote.dart) escolhe até 3 fotos por patologia e enfileira; a fila espera 6 s entre pedidos (limite por minuto do plano gratuito). "Sugestões da IA" (lib/screens/ia_conferencia.dart) mostra todas as sugestões, com Usar tudo por item e "Usar todas" (só o que está vazio ou substituir tudo).
- Estilo dos textos da IA: técnico e curto, definido num lugar só (lib/ia/estilo.dart) e usado em todos os pedidos. Os exemplos da biblioteca servem de vocabulário, não de tamanho.
