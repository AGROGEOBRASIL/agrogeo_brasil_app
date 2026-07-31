# ENTREGA — PROMPT 2 (App Flutter, Android e GeoPDF offline)

Data: 31/07/2026. Executado sobre o branch `fix/auditoria-acesso-financeiro`,
HEAD `5b0bddd` (baseline completo com diffs em scratchpad da sessão —
`baseline-prompt2.txt` / `.diff`). **Nada foi commitado, publicado, instalado
por ADB nem escrito em produção.** Alterações locais pré-existentes (Manifest
sem permissões de mídia, MainActivity com.example com o canal de downloads,
pubspec sem permission_handler) foram preservadas/integradas — sem reset ou
checkout destrutivo.

Observação de escopo: os itens 1 (isolamento por UID, fail-closed do gestor) e
parte do 2 (motor financeiro canônico) já haviam sido entregues no commit
`5b0bddd`; aqui foram AUDITADOS e completados (nenhuma consulta decisiva por
nome restou — `where` só por `clienteUid`/`gestorId`/`userId`).

## 1. Arquivos alterados e motivo

### Financeiro do gestor (item 2)
| Arquivo | O quê |
|---|---|
| `lib/screens/gestor_acertos_page.dart` | Passa a calcular TUDO pelo `financeiro_app_core.dart` (pago = historicoPagamentos via `calcularReceitaOS`; pendente = `valorReceberGravado` com piso; vencido = `calcularVencido` Regra C/parcelas; badge = `derivarStatusPagamento`). Fórmulas paralelas (entrada+recebido, vencido por dataPrevista) e parsing numérico próprio REMOVIDOS. Filtra canceladas e filhas de pacote como o painel. Agrupamento por `clienteUid|fazenda` (sem misturar homônimos); fail-closed com `gestorId` vazio; erro de `permission-denied` com mensagem própria. App segue leitor: zero escrita financeira. |

### Notificações e FCM (item 3)
| Arquivo | O quê |
|---|---|
| `lib/services/fcm_service.dart` | Reescrito: singleton; `onTokenRefresh` grava o token rotacionado em `dispositivosTokens/{uid}` (com `atualizadoEm`); `removerTokenAtual()` desassocia doc + `deleteToken()` no logout com timeout de 4s cada (logout offline NUNCA bloqueia); handler de clique REMOVIDO daqui — havia dois responsáveis (main.dart e fcm_service) e um toque podia abrir dois chats, um deles com `clienteNome: 'Cliente'` placeholder. Clique agora é só do `main.dart` (`_navigateToOS`, com dados reais). |
| `lib/screens/painel_page.dart` | Logout chama `FCMService().removerTokenAtual()` ANTES do `signOut` (best-effort). |
| `lib/models/notificacao_app.dart` (novo) | Parser puro e tolerante: contrato `app_v1` + legado do app (Timestamp/`read`) + legado do painel (`titulo`/`corpo`/`criadoEm`/`lida`); datas como Timestamp (duck-typing), `{seconds}`, ISO ou millis; booleanos ausentes = não-lida; ordenação local. |
| `lib/screens/notifications_panel.dart` | Diagnóstico de produção REMOVIDO (botão de debug que lia a coleção `notificacoes` INTEIRA e criava notificações de teste). Usa o parser novo; ordena localmente (query só por igualdade — sem índice novo); marcar-como-lida grava `read` E `lida` + `readAt`; erro `permission-denied` distinguível de vazio; casts seguros. |
| `lib/services/notification_service.dart` | Notificações criadas pelo app agora saem no contrato `app_v1` (`contrato`, `read`+`lida`, `clienteId` quando a O.S. tem); casts de `Timestamp` endurecidos (docs legados com tipos mistos não crasham). |

### Chat e anexos (item 4)
| Arquivo | O quê |
|---|---|
| `lib/screens/os_chat.dart` | `_sendMessage` reescrito: ID único criado no cliente e usado no doc global `mensagens/{id}`, na subcoleção e no caminho do anexo; global + subcoleção + `ultimaMensagem*` da O.S. num ÚNICO `WriteBatch` (sem doc órfão); mensagens novas levam `osId`, `clienteId` e `clienteUid` (lidos do doc da O.S. — nunca de nome); upload de anexo vai SOMENTE para o layout novo `clientesApp/{clienteUid da O.S.}/ordens/{osId}/mensagens/{messageId}/{arquivo}` com MIME REAL (`mime_utils.dart`) e estado durável em `operacoesUpload/upload_<messageId>` (enviando → arquivo_enviado → concluido, best-effort). **O app NÃO escreve mais no layout legado por nome** (Prompt 2: legado é somente leitura — era o furo de upload cruzado); O.S. sem `clienteUid` ou permission-denied (rules ainda não publicadas) bloqueiam o anexo com mensagem clara, sem caminho placeholder. Leitura dos anexos antigos preservada. |
| `lib/utils/mime_utils.dart` (novo) | Tabela extensão→MIME real (PDF/KML/imagens/vídeo/áudio/txt); desconhecido → octet-stream (as rules decidem pela extensão). Normaliza o caminho WhatsApp. |

### Canal Android de downloads (item 5)
| Arquivo | O quê |
|---|---|
| `android/.../br/com/agrogeo/agrogeo_brasil_app/MainActivity.kt` | Recebeu a implementação do canal `agrogeo_brasil_app/downloads` (estava na Activity NÃO carregada — canal morto em produção). Canal `incoming_files` do GeoPDF preservado byte a byte. Melhorias: MIME por extensão no MediaStore; nome repetido resolvido (MediaStore renomeia e o caminho devolvido consulta o nome REAL; pré-Android 10 gera "arquivo (1).pdf"); falha de escrita apaga a entrada pendente (sem arquivo fantasma); Android ≤9 escrita direta / 10+ MediaStore sem permissão de storage. |
| `android/.../com/example/agrogeo_brasil_app_main/MainActivity.kt` | Neutralizada: virou stub vazio documentado (a implementação local não commitada foi MOVIDA, não perdida — cópia no baseline diff). |

### GeoPDF — pendência, offline, dedup e sessão (itens 6 e 7)
| Arquivo | O quê |
|---|---|
| `lib/modules/geopdf/services/geopdf_session.dart` (novo) | Escopo de usuário injetável (módulo continua sem NENHUM import de Firebase — 100% offline). |
| `lib/modules/geopdf/services/pending_import_store.dart` (novo) | Arquivo recebido deslogado é copiado NA HORA do cache volátil para `documents/geopdf_pendentes/` + registro durável em prefs; `consume()` remove o registro antes de importar (retomada exatamente 1x); falha na retomada devolve a pendência. |
| `lib/modules/geopdf/services/incoming_file_router.dart` | Porteiro de login: deslogado → stash + aviso ("a importação continua sozinha depois do login"); logado → fluxo normal; mensagem própria para arquivo já importado (dedup). Classificação usa o nome ORIGINAL nas retomadas. `handle()` devolve o DESFECHO (`true` definitivo / `false` falha recuperável) — a retomada só apaga o arquivo preservado quando o desfecho é definitivo; falha (erro de import, KML sem mapa para receber) devolve a pendência. |
| `lib/modules/geopdf/services/geopdf_store.dart` | Índice e diretório separados POR UID (`geopdf/<uid>/`); usuário B não vê mapa de A; dados legados (pré-separação) migram 1x para o primeiro usuário logado (arquivos movidos junto; falha de migração mantém o legado intacto); `findByHash` para dedup. |
| `lib/modules/geopdf/services/geopdf_importer.dart` | SHA-256 do conteúdo antes de importar; mesmo arquivo → devolve o mapa EXISTENTE (`alreadyExisted`), sem cópia nova. |
| `lib/modules/geopdf/models/geopdf_map.dart` | Campo `fileHash` (tolerante a null em mapas antigos). |
| `lib/main.dart` | Injeta o resolver de uid do GeoPDF; retomada pós-login via `authStateChanges` (cobre cold start já logado; guard de reentrância) honrando o desfecho do router (só apaga o arquivo em desfecho definitivo); login feito com o app iniciado deslogado agora também grava o token FCM (`salvarToken` no listener pós-login — antes só as notificações eram inicializadas); **fix de OFFLINE**: `AuthWrapper._prepararSessao` não trava mais o usuário na tela de erro quando `reload()/getIdToken(true)` falham SEM rede — sessão local persistida segue para o Painel (GeoPDF local + cache do Firestore). Logout NÃO apaga mapas locais (separação por UID cobre a troca de usuário). |
| `lib/services/acesso_usuario_service.dart` | `resolverAcesso` PROPAGA a falha de leitura de `clientes` em vez de engolir — sem leitura bem-sucedida é impossível afirmar "visitante", e o desfecho engolido rebaixava cliente/gestor para visitante ao reabrir offline (sobrescrevendo o perfil salvo). Com a propagação, o `painel_page` cai no perfil já guardado em SharedPreferences. |

### iOS (item 8) — nada alterado além do já existente; ver bloqueadores na seção 6.

### Código morto / análise (item 9)
| Arquivo | O quê |
|---|---|
| REMOVIDOS: `lib/services/auth_service.dart` (chamava callable `getClientByCpf` e criava usuário no cliente — fluxo morto), `firebase_sync_service.dart` (bucket hardcoded + callables), `firebase_import_service.dart`, `firestore_service.dart`, `os_service.dart`, `lib/firebase_mensagens_options.dart` (config de 2º projeto Firebase não usada), `lib/firebase_storage_list_service.dart` + `firebase_storage_viewer_utils.dart` (listagem legada por nome), `lib/documentos_cliente.dart`, `lib/utils/storage_url_helper.dart` | Nenhum era importado por código vivo nem por teste (verificado por grep de imports). |
| `lib/screens/pdf_viewer_screen.dart` | 5× `use_build_context_synchronously` corrigidos (messenger/navigator capturados antes do gap assíncrono). |
| `lib/screens/os_detalhes_etapas_page.dart`, `lib/screens/pdf_service.dart` | Lints menores (curly braces; import desnecessário). |
| `pubspec.yaml` | Declaradas dependências que o código importa: `crypto` (dedup GeoPDF), `syncfusion_flutter_core` (licença no main), e em dev: `path_provider_platform_interface` + `plugin_platform_interface` (mocks dos testes). `permission_handler` continua removido (alteração local preservada). |

### Testes novos
`test/geopdf_sessao_pendencia_test.dart` (6 testes), `test/notificacao_parser_test.dart` (10), `test/canais_nativos_test.dart` (7).

## 2. Contrato do app com o Prompt 1

- **Vínculo:** consultas por `clienteUid == auth.uid` (dono) e `gestorId` +
  `clienteUid` alvo (gestor, fail-closed). `clienteId`/`clienteUid` gravados
  nas mensagens novas quando disponíveis; nome/CPF só exibição.
- **Financeiro:** app 100% leitor; espelho fiel do motor canônico em TODAS as
  telas de dinheiro (Acordos, fazendas do gestor e agora acertos do gestor).
  Nunca deriva/grava `statusPagamento`.
- **Notificações:** consome `notificacoes` (`userId == uid`) nos 3 formatos;
  cria no contrato `app_v1`; nunca toca `notificacoesPainel`.
- **Chat/Storage:** grava SOMENTE no layout novo `clientesApp/...` + estado
  `operacoesUpload` (clienteUid = uid de quem envia, como as rules exigem);
  o legado por nome é apenas LEITURA de anexos antigos — nenhuma escrita.
  Consequência de sequenciamento: anexos novos só voltam a funcionar depois
  que o `storage.rules` do Prompt 1 for publicado (mensagens de texto seguem
  normais; o app mostra aviso claro no intervalo).
- **Tokens:** `dispositivosTokens/{uid}` com refresh e desassociação no logout.
- **Push backend:** o Prompt 1 apenas PREPAROU o contrato — **não existe
  Function de push em produção**; as notificações do app continuam sendo as
  locais geradas pelos listeners + FCM já existente.

## 3. Resultado exato de análise e testes

| Comando | Resultado |
|---|---|
| `flutter pub get` | OK (resolvido durante o analyze; `crypto 3.0.6` e demais baixados) |
| `flutter analyze` | **0 errors, 0 warnings, 86 infos** (baseline tinha 97; os 86 restantes são cosméticos pré-existentes: `withOpacity` deprecado, `sort_child_properties_last`, interpolação) |
| `flutter test` | **94/94 passaram** (72 pré-existentes + 22 novos, incluindo TODOS os GeoPDF) |
| `node --check` | N/A — nenhum JavaScript foi alterado neste prompt |

Cobertura nova: importação pendente antes do login ✓; retomada 1x ✓;
persistência após restart ✓; dedup ✓; A não vê mapa de B ✓; migração do
legado ✓; parsing dos formatos de notificação (novo + 2 legados) ✓; mocks dos
2 MethodChannels (downloads e incoming_files, incluindo erro nativo) ✓; MIME ✓.

## 4. Fluxo site → download → "Abrir com" → login → offline

1. Usuário baixa o GeoPDF do site e escolhe **"Abrir com AGROGEO BRASIL"**
   (PDF por MIME; KML por MIME ou octet-stream com extensão/sniffing).
2. Nativo copia o `content://` para `cache/incoming/` e entrega ao Flutter.
3. **Deslogado:** o arquivo é copiado imediatamente para
   `documents/geopdf_pendentes/` (persistente e privado) + registro durável;
   aviso na tela; o app já está mostrando login/primeiro acesso (CPF +
   e-mail + senha, sem etapa nova). Fechar/reabrir o app não perde nada.
4. **Após autenticar:** a pendência é consumida UMA vez e o arquivo importado
   (dedup por SHA-256 — retomadas/reaberturas não duplicam) e o mapa abre.
5. **Offline:** com o import feito e ≥1 login válido, mapa (raster pdfx),
   GPS, painel UTM SIRGAS 2000, medição de área, salvar/renomear/excluir
   medições e importar/exportar KML funcionam em modo avião — o módulo não
   tem nenhum import de Firebase; a reabertura offline foi desbloqueada no
   `AuthWrapper`. Sem autorização do painel para importar; sem dependência de
   fazenda/OS.
6. **Precisam de internet (documentado):** primeiro login/primeiro acesso,
   recuperação de senha e o download inicial do GeoPDF no site.

## 5. Limitações que só o aparelho verifica

- Intents reais de "Abrir com"/ACTION_SEND (WhatsApp octet-stream), cold vs
  warm start (comandos adb no CLAUDE.md).
- Canal de downloads REAL (MediaStore Android 10/11+, nome repetido, abrir
  PDF via FileProvider) — mocks Dart cobrem só o contrato.
- FCM: recebimento de push, `onTokenRefresh` real, desassociação no logout
  com/sem rede. Teste VM de token/logout não é viável sem emulador do
  Firebase (plugins nativos); ficou para o Prompt 3.
- GPS/raster (`geolocator`/`pdfx`), modo avião de ponta a ponta.
- Upload de anexo no layout novo contra as rules REAIS (depende da
  publicação do Prompt 1; fallback legado cobre o intervalo).

## 6. Bloqueadores específicos do iOS (nada foi inventado)

1. `PRODUCT_BUNDLE_IDENTIFIER = com.example.agrogeoBrasilAppMain` (placeholder;
   o app publicado usa outro bundle — precisa do valor oficial + signing).
2. **Não existe** `ios/Runner/GoogleService-Info.plist`.
3. `lib/firebase_options.dart` **não tem bloco iOS** (lança UnsupportedError;
   precisa de `flutterfire configure` com o app iOS real do projeto).
4. Push iOS: sem entitlement `aps-environment`/capability configurável daqui;
   exige Xcode + APNs key.
5. `CFBundleDisplayName` = "Agrogeo Brasil App Main" (cosmético; produção
   deve ser "AGROGEO BRASIL").
   ✔ Já corretos: `NSLocationWhenInUseUsageDescription`, document types
   PDF/KML + UTI do KML, AppDelegate com canal `incoming_files`.
   Em Windows não foi feito (nem alegado) build/teste iOS.

## 7. Instruções para o Prompt 3 (validação integrada)

1. **Ordem de publicação** (inalterada da Correção Final): Functions →
   índices → backfill CPF (após unificar o CPF duplicado) → painel +
   firestore.rules juntos → storage.rules → migração de pacotes.
   **ATENÇÃO ao acoplamento do chat:** este app NÃO escreve mais no Storage
   legado; anexos novos só funcionam com o `storage.rules` novo publicado.
   Publicar o app nas lojas SOMENTE junto/depois do storage.rules (texto do
   chat funciona no intervalo; anexo mostra aviso). Depois da publicação, o
   `allow create` legado do chat nas rules pode ser removido de imediato —
   nenhuma versão do app novo depende dele.
2. **Gap de MIME nas rules novas**: `anexoValido` não aceita
   doc/docx/xls/xlsx — o picker do chat oferece essas extensões. Antes do
   deploy do storage.rules, adicionar os MIMEs do Office (ou restringir o
   picker), senão anexos Office passam a falhar também no caminho legado.
3. No aparelho: rodar os adb-intents do CLAUDE.md (PDF/KML, cold/warm,
   octet-stream), testar deslogado → login → retomada → modo avião;
   validar "Salvar em Downloads" (canal religado) em Android 10 e 13+;
   FCM token/logout; badge de mensagens (`mensagens.clienteUid` novo).
4. Build final: bump de versão + `flutter build appbundle --release`
   (keystore `agrogeo_keystore.jks`). Nada foi instalado nesta etapa.

## 8. Confirmação

Nenhum commit, push, deploy, publicação em loja, instalação por ADB ou
escrita em Firestore/Storage/Auth/Functions de produção foi realizado.
Testes rodaram exclusivamente em VM com mocks locais.
