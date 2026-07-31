# PROMPT 2 — Aplicativo Flutter, Android e GeoPDF offline

Execute esta etapa somente depois de concluir o Prompt 1. Corrija os arquivos originais do aplicativo, mas não publique nem instale no aparelho ainda.

## Projetos

- Aplicativo: `C:\agrogeo_brasil_app`
- Painel para consultar o contrato produzido no Prompt 1: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\painel-agrogeo-main`
- Regras/Functions/testes: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\backup-firestore`

Leia integralmente `C:\agrogeo_brasil_app\AGENTS.md`. Leia o relatório final do Prompt 1 e inspecione os diffs reais; não suponha que tudo foi concluído apenas porque estava solicitado.

## Autorizações e limites

- Você está autorizado a corrigir os arquivos originais do app.
- Preserve todas as alterações locais existentes. Não use reset, checkout destrutivo ou limpeza do working tree.
- Antes de editar, registre branch, HEAD, `git status` e diffs relevantes.
- Use `apply_patch` para edições manuais.
- Não faça commit, push, deploy, upload para lojas nem instalação por ADB.
- Não escreva em Firestore, Storage, Auth ou Functions de produção.
- Testes Firebase devem usar emuladores/mocks.
- Pode gerar build local de diagnóstico se necessário, mas o APK final será preparado no Prompt 3.

## Decisões de produto obrigatórias

1. O primeiro acesso continua por **CPF + e-mail + senha**. Não adicionar OTP, aprovação ou convite.
2. O fluxo prioritário do GeoPDF deve ser:
   - usuário encontra o GeoPDF no site;
   - baixa o arquivo;
   - escolhe “Abrir com AGROGEO BRASIL”;
   - se estiver deslogado, o app preserva o arquivo e mostra login/primeiro acesso;
   - após autenticar, o arquivo é importado e aberto automaticamente;
   - depois da importação e de pelo menos um login válido, mapa, GPS, UTM, medições e KML devem funcionar sem internet.
3. Não exigir autorização do painel para importar um GeoPDF baixado pelo usuário.

## Objetivo

Adaptar o Flutter ao contrato aditivo do Prompt 1, corrigir os problemas de sessão/notificação/nativo e garantir uso confiável do GeoPDF offline.

## Trabalho obrigatório

### 1. Vínculo e isolamento de dados

- Confirmar que todas as consultas do cliente usam `clienteUid == auth.uid` ou `clienteId` resolvido de forma segura.
- Confirmar que o modo gestor exige simultaneamente `gestorId` válido e o proprietário/alvo correto; comportamento deve ser fail-closed.
- Manter leitura compatível de documentos antigos sem relaxar o isolamento entre clientes.
- Remover fallbacks perigosos por nome nas decisões de autorização. Nome pode continuar somente para exibição e agrupamento legado controlado.
- Tratar campos ausentes, tipos mistos e `null` sem crash ou carregamento infinito.
- Todo `StreamBuilder`/listener relevante deve apresentar erro útil ou estado vazio distinguível de `permission-denied`.

### 2. Financeiro e gestor

- Fazer `gestor_acertos_page.dart` usar o mesmo `financeiro_app_core.dart` utilizado por Acordos e demais telas.
- Eliminar fórmulas financeiras paralelas, parsing numérico inconsistente e fallback de dono por nome.
- Filtrar canceladas, filhas via pacote e demais categorias exatamente como o contrato canônico determina.
- O aplicativo é leitor financeiro; não deve escrever pagamentos, comissões, margem ou despesas.

### 3. Notificações e FCM

- Remover ou esconder definitivamente recursos de diagnóstico que consultem coleções inteiras ou criem notificações de teste em produção.
- Suportar de forma segura o contrato novo e os dois formatos legados enquanto existirem.
- Corrigir casts de `Timestamp`, booleanos `read/lida` ausentes e listeners sem tratamento de erro.
- Manter apenas um responsável por processar clique em notificação, evitando abrir dois chats.
- Implementar `onTokenRefresh` e ciclo de vida correto do token.
- No logout, remover/desassociar o token do usuário anterior antes de limpar a sessão, sem impedir logout offline.
- Não afirmar que existe push backend se o Prompt 1 apenas o preparou localmente.

### 4. Chat e anexos

- Adaptar o app ao contrato canônico e aos novos caminhos do Storage definidos no Prompt 1, com fallback somente de leitura para paths antigos.
- Nunca construir path com `clienteNome: 'Cliente'` ou outro placeholder.
- Mensagens novas devem ter `osId`, `clienteId` e `clienteUid` quando disponíveis.
- Usar ID único/repetível e estados de upload para não deixar documento ou arquivo órfão.
- Normalizar MIME de PDF/KML/arquivos recebidos de WhatsApp.

### 5. Canal Android de downloads

- Mover a implementação de `MethodChannel('agrogeo_brasil_app/downloads')` para a `MainActivity` realmente carregada pelo Manifest: pacote `br.com.agrogeo.agrogeo_brasil_app`.
- Preservar integralmente o canal `agrogeo_brasil_app/incoming_files` usado pelo GeoPDF.
- Eliminar ou neutralizar a duplicação de `MainActivity` somente se isso for seguro e não apagar trabalho local.
- Tratar Android 10 e Android 11+ com MediaStore, nomes repetidos, erros e MIME correto.
- Criar testes Dart/mocks do canal quando possível; teste real ficará para o cabo.

### 6. GeoPDF — abertura simples e persistência offline

- Auditar o fluxo `ACTION_VIEW`, `ACTION_SEND`, `onNewIntent`, cold start e warm start.
- Aceitar PDF e KML com MIME correto ou `application/octet-stream` quando a extensão permitir.
- Ao receber arquivo com usuário deslogado:
  - copiar imediatamente para uma área persistente e privada do app, não depender somente do cache temporário;
  - registrar uma importação pendente durável;
  - abrir login/primeiro acesso;
  - retomar exatamente uma vez após autenticação;
  - não perder o arquivo ao fechar/reabrir o app durante o login.
- Depois de importar:
  - GeoPDF original, metadados geográficos, raster/cache necessário e medições devem permanecer após reiniciar o app;
  - abrir mapa não pode depender de Firestore, Storage ou Functions;
  - GPS, UTM SIRGAS 2000, medição de área, salvar/renomear/excluir medições e importação/exportação local de KML devem funcionar em modo avião;
  - falhas de rede não podem bloquear a lista de mapas locais.
- Evitar duplicar o mesmo arquivo em cada retomada. Usar hash/path canônico ou identificador persistente.
- Não tornar o GeoPDF dependente de acesso prévio a fazenda/OS no painel.

### 7. Sessão e modo offline

- Um usuário que já autenticou e não fez logout deve conseguir reabrir o app offline e acessar seus GeoPDFs locais.
- Logout, troca de usuário e remoção de conta devem limpar contexto de cliente/gestor e dados sensíveis de sessão.
- Não apagar mapas locais automaticamente no logout sem decisão explícita do produto; impedir que outro usuário veja os mapas do anterior usando separação por UID ou bloqueio adequado.
- Documentar que primeiro login, recuperação de senha e download inicial precisam de internet.

### 8. iOS — preparar sem inventar credenciais

- Auditar bundle ID, `firebase_options.dart`, `GoogleService-Info.plist`, URL/document types, permissões e AppDelegate.
- O app publicado usa bundle diferente do placeholder local. Não inventar configuração Firebase nem substituir arquivos por dados de outro projeto.
- Corrigir apenas o que puder ser comprovado por arquivos oficiais existentes. Registrar como bloqueador qualquer dado de signing/Firebase ausente.
- Em Windows, não alegar que build/teste iOS foi concluído.

### 9. Código morto, dependências e análise

- Remover ou isolar serviços que chamam Functions inexistentes, regiões placeholder ou buckets errados, desde que não sejam usados.
- Declarar diretamente dependências importadas pelo código.
- Corrigir o warning e os problemas de maior risco do `flutter analyze`, priorizando null-safety, contextos assíncronos e APIs que podem quebrar.
- Não fazer refatoração arquitetural ampla nem introduzir Provider/Riverpod/Bloc/GetX.

## Testes obrigatórios

- `flutter pub get`.
- `flutter analyze`, registrando contagem exata de errors/warnings/infos.
- `flutter test`, incluindo todos os testes GeoPDF.
- Criar testes para:
  - importação pendente antes do login;
  - retomada após login;
  - persistência após restart;
  - deduplicação de importação;
  - usuário A não ver mapa privado de B;
  - parsing dos dois esquemas de notificação;
  - token/logout;
  - mocks dos MethodChannels.
- Executar `node --check` em qualquer JavaScript eventualmente alterado por necessidade de integração.
- Não usar Firebase de produção nos testes.

## Entrega e condição de parada

Ao terminar, pare sem instalar nem publicar. Entregue:

1. arquivos alterados e motivo;
2. contrato do app com o Prompt 1;
3. resultado exato de análise e testes;
4. descrição do fluxo site → download → abrir com → login → offline;
5. limitações que só podem ser verificadas em aparelho;
6. bloqueadores específicos do iOS;
7. instruções para o Prompt 3 fazer a validação integrada;
8. confirmação de que não houve deploy, instalação ou escrita em produção.

