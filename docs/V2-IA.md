# Inspeção IA (v2, experimental)

Segundo app, separado da v1 (Inspeção Predial 1.0.x, que continua na branch `main`).

- Branch própria; nunca é mesclada na `main`. Correções da v1 podem vir da `main` para cá.
- Workflow `build-v2.yml`: gera APK e zip Windows como **pré-release** `v2.0.N` (não vira o "latest" da v1).
- Android: `br.eng.fernandobacelar.inspecao_predial_ia`, nome "Inspeção IA", ícone roxo. Instala ao lado da v1.
- Windows: dados em `Documentos\Inspecao Predial IA`.
- Google Drive: pasta "Inspeção Predial IA" (a v1 usa "Inspeção Predial"). Desconectar na v2 não revoga o login da v1.
- IA: Google Gemini (REST), plano GRATUITO do AI Studio (escolha do Fernando; a assinatura Google AI Pro não vale para a API). Chave digitada no app, guardada em ia.json na pasta de dados (não sincroniza). Tela: ícone de estrela na tela de obras, com aviso de que no plano gratuito o Google pode usar as fotos.
- Etapa 3 (analisar foto): botão "Sugerir com IA" na tela da patologia (lib/ia/analise.dart). Envia até 3 fotos + ditado, pede JSON com formato fixo (descrição, Piso/Parede/Teto, recomendação, criticidade, prazo, observação) e usa as últimas patologias completas como exemplo de estilo. Sugestões aparecem num painel roxo; só entram no item ao tocar "Usar"/"Usar tudo". Fila offline em ia_fila.json (lib/ia/fila.dart): roda ao abrir/voltar ao app e a cada 3 min; erros 5xx são repetidos sozinhos (3 tentativas), sem internet/limite ficam na fila.
