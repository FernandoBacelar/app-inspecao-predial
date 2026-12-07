# App de Inspeção Predial

App Flutter (Android, Galaxy Z Fold 6) para vistorias em campo, 100% offline:
obra → área vistoriada → ambiente → patologias (fotos, ditado, Piso/Parede/Teto,
recomendação, criticidade, prazo) → relatório PDF no padrão do Eng. Fernando Bacelar.

## Instalar / atualizar no Fold

Abra no celular: **Releases → última versão → `inspecao-predial.apk`**
(link fixo: `releases/latest/download/inspecao-predial.apk`).

Cada push na `main` gera um APK novo no GitHub Actions, com número de versão maior
e a mesma assinatura — instala por cima sem perder os dados.

## Ditado offline

Usa o reconhecimento de voz nativo do Android. Para funcionar sem internet, baixe o
pacote **Português (Brasil)** em: Configurações → Gerenciamento geral → Reconhecimento
de voz / Google → Idiomas offline.

## Build

Não há ferramentas locais: a pasta `android/` é gerada no CI (`flutter create`) e
ajustada por `tool/patch_android.py`. A assinatura usa os secrets
`KEYSTORE_BASE64` e `KEY_PASSWORD` (a chave fica fora do repositório).

Especificação: [docs/ESPECIFICACAO.md](docs/ESPECIFICACAO.md)
