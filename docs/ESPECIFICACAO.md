# App de Inspeção Predial — Especificação v1

Responsável: Eng. Fernando Bacelar
Uso: pessoal (só o Fernando), em campo.

## 1. Tecnologia

- **Flutter** (padrão para este e os próximos apps; mesmo código serve Android e iOS no futuro)
- Plataforma alvo agora: **Android** — Samsung Galaxy Z Fold 6
- Deve funcionar **100% offline** em campo
- Layout pensado para os dois modos do Fold:
  - **Fechado**: captura rápida com uma mão
  - **Aberto**: revisão e edição com mais espaço

## 1.1 Como construir e entregar (IMPORTANTE)

- **Não instalar Flutter, Android SDK nem Android Studio no computador do Fernando.** Ele não quer configurar ferramentas locais.
- Criar um **repositório novo no GitHub** na conta **FernandoBacelar** (e-mail fbacelarp). Nome sugerido: `app-inspecao-predial`.
- Configurar **GitHub Actions** para compilar o app Flutter **na nuvem** a cada push na branch principal e gerar o **APK de release** (assinado para instalação direta, sem Play Store).
- Publicar o APK como **Release do GitHub** (ou artefato do workflow) com um link fácil de abrir **direto no Fold**, para baixar e instalar — o mesmo jeito que ele já usa nos outros apps.
- Cada nova versão: incrementar o número da versão para o Android aceitar a atualização por cima da anterior, sem perder os dados.
- Fluxo do Fernando: pede a mudança ao Claude Code → Claude Code faz commit e push → GitHub gera o APK → Fernando baixa e instala no Fold.
- Ao final de cada entrega, informar o link do APK.

## 2. Fluxo em campo

1. Escolher ou criar a **Obra / Condomínio** (ex.: Villaggio Del Mare)
2. Escolher ou criar a **Área vistoriada** (ex.: Apartamento 1001, Subsolo 02, Térreo, Coberta)
3. Escolher ou criar o **Ambiente** (ex.: Sala de estar/jantar, Cozinha, Casa de bombas)
4. Tirar a **foto** (pode ter mais de uma foto por item)
5. **Ditar** a descrição — transcrição pelo **reconhecimento de voz offline nativo do Android** (pacote pt-BR baixado no celular); texto editável depois
6. Marcar com um toque: **Piso / Parede / Teto** (pode marcar mais de um)
7. Campos opcionais, preenchíveis **na hora ou depois**:
   - Recomendação técnica
   - Criticidade: **Mínima / Média / Crítica**
   - Prazo (ex.: 1 mês, 3 meses, 6 meses)
8. Opção de marcar o ambiente como **"inspecionado sem patologias aparentes"** (sem foto obrigatória)

O app deve sinalizar itens **incompletos** (sem recomendação, criticidade ou prazo) antes de gerar o relatório.

## 3. Armazenamento

- Tudo fica **no celular**:
  - Fotos numa pasta do app, organizadas por obra / área / ambiente
  - Dados num **banco local** (ex.: SQLite/Drift ou Isar), cada patologia ligada às suas fotos
- Numeração automática das fotos (equivalente ao campo "ARQUIVO" do relatório)
- **Backup no OneDrive** quando houver internet (pode ficar para uma segunda versão)

## 4. Relatório (PDF) — padrão adotado

Modelo de referência: PDF **"Vistoria Villaggio Del Mare - AreaComum"** (Google Drive).
Gerado no próprio celular, offline.

### 4.1 Cabeçalho (todas as páginas)
- RELATÓRIO DE INSPEÇÃO PREDIAL
- **ENGENHEIRO FERNANDO BACELAR** (somente ele — o nome de Kaline Mota sai)
- CONDOMÍNIO: [nome] · ÁREA VISTORIADA: [área] · DATA

### 4.2 Parte 1 — Tabela resumo (por área vistoriada)
Colunas:
| Ambiente | Piso | Parede | Teto | Descrição da patologia | Recomendações técnicas | Foto | Criticidade | Prazo |

Ao final da tabela:
- **Parecer da vistoria**: [ ] Com pontos a corrigir / [ ] Sem pontos a corrigir (preenchido automaticamente conforme existam patologias)
- Campos de **Assinatura do cliente** e **Assinatura do responsável**

### 4.3 Parte 2 — Relatório fotográfico
- **Duas fichas por página**
- Cada ficha contém: Local · Arquivo (nº da foto) · Data · Foto · Descrição · Recomendações técnicas · Criticidade · Prazo

### 4.4 Rodapé (todas as páginas)
- FERNANDO BACELAR — CREA-CE 41.422 D — 98211.4587
- "Página X de Y"

## 5. Telas (v1)

1. Lista de obras
2. Obra → lista de áreas vistoriadas
3. Área → lista de ambientes (com indicador: sem patologia / com patologia / incompleto)
4. Captura (câmera + botão de ditado + Piso/Parede/Teto + campos opcionais)
5. Edição de um item (texto, fotos, campos)
6. Gerar relatório PDF (por área ou da obra inteira) + compartilhar

## 6. Fora da v1 (depois)

- Backup/sincronização com OneDrive
- Biblioteca de recomendações técnicas prontas (frases que se repetem muito)
- Versão iOS
- Outras funções a definir
