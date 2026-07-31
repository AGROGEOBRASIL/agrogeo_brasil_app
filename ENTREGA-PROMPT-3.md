# ENTREGA — PROMPT 3 (Integração final, dry-runs, emuladores e APK)

Data: 31/07/2026. Executado sobre o estado real dos três projetos após os
Prompts 1, 2 e a Correção Final. **Nada foi publicado, commitado, instalado por
ADB nem escrito em produção** — todo acesso à produção foi somente leitura
(dry-runs e inventário). Emuladores e testes rodaram localmente.

Observação de estado encontrada: o painel está no branch
`codex/corrigir-integridade-cadastro` com as mudanças do Prompt 1/Correção
Final **já commitadas** em `e81ef9e` ("corrige integridade e autonomia das
ordens de serviço") — commit pré-existente a esta sessão, não meu. O remote já
está sem o token embutido (URL limpa). As correções DESTA etapa estão no
working tree (não commitadas), rastreáveis por `git diff`.

---

## 1. Resumo das alterações dos três prompts

- **Prompt 1 + Correção Final (painel/Firebase):** contrato canônico
  (`clienteId`/`clienteUid`/`gestorId`/CPF com reserva transacional), dados
  gerenciais em `privado/financeiro`, Callables idempotentes (acesso, marco,
  `sincronizarStatusPagamentoOS`), rules Fase 2+3 (allowlist operacional,
  autonomia do técnico por UID com fechamento mensal, wildcard do privado
  consertado), storage.rules com raiz nova `clientesApp/` validada por vínculo
  real, 8 índices novos, exclusões recuperáveis, notificações do painel em
  `notificacoesPainel`. Detalhes: `ENTREGA-PROMPT-1.md` + `ENTREGA-CORRECAO-FINAL.md`.
- **Prompt 2 (app Flutter):** financeiro 100% leitor espelhando o motor
  canônico, FCM com rotação/desassociação de token, notificações tolerantes aos
  3 formatos, chat em WriteBatch com Storage novo + MIME real, canal Android de
  downloads religado no MainActivity correto, GeoPDF com pendência de login,
  dedup SHA-256, separação por UID e offline destravado. Detalhes:
  `ENTREGA-PROMPT-2.md`.
- **Prompt 3 (esta etapa):** revisão cruzada do contrato com correção de 5
  divergências reais (abaixo), reescrita fail-closed do backfill global,
  3 planos read-only novos (clienteId, notificações legadas, manifesto
  Storage), 10 dry-runs classificados, todas as suítes de emulador verdes,
  validação Flutter completa e APK debug para teste por cabo.

## 2. Arquivos modificados NESTA etapa (Prompt 3)

**App (`C:\agrogeo_brasil_app`):**
- `lib\utils\mime_utils.dart` — MIMEs reais de doc/docx/xls/xlsx (gap do picker).
- `test\canais_nativos_test.dart` — contrato novo de MIME Office (+1 teste).

**Painel (`...\Downloads\agrogeo painel\painel-agrogeo-main`):**
- `scripts\chat.js` — mensagens novas levam `senderId` (dual-write com
  `senderUid`) e `lida: false`; o marcador do painel não marca mais mensagem
  interna como lida (isso é papel do cliente no app). Corrige: badge do app
  sempre 0 e marcar-como-lida inoperante para mensagens do painel.
- `scripts\clientes-lista.js` — exclusão de cliente também limpa o Storage do
  layout novo `clientesApp/{authUid}` (antes os anexos ficavam órfãos).

**Firebase (`...\Downloads\agrogeo painel\backup-firestore`):**
- `firestore.rules` — `ehDonoDaOSPorId` defensivo (`.get(campo,'')` +
  `clienteUidPacote`); antes, O.S. legada sem `clienteUid` deixava o dono ver a
  O.S. mas não abrir o chat.
- `storage.rules` — (a) `anexoValido` aceita MIMEs Office e as extensões
  doc/docx/xls/xlsx no fallback octet-stream; (b) `vinculadoNaOS` aceita
  `ownerUid == clienteUidPacote` (filha de pacote — o painel já usava esse
  fallback no caminho).
- `BACKFILL-clienteUid-global.js` — **reescrito fail-closed**: match
  determinístico (clienteId > CPF > nome sem homônimo), NUNCA sobrescreve uid
  divergente (nem com `--aplicar`), grava só a classe AUTOMATICO, relatório nas
  5 classes exigidas.
- `PLANO-clienteId-fazendas-os.js` (novo, sem modo de escrita).
- `PLANO-notificacoes-legadas.js` (novo, sem modo de escrita).
- `MANIFESTO-storage-novo.js` (novo, sem modo de escrita) + saída
  `_MANIFESTO-storage-novo.json`.

## 3. Resultados exatos

| Verificação | Resultado |
|---|---|
| `node --check` painel (19 JS alterados) | 19/19 OK |
| `node --check` scripts backup-firestore (10) | 10/10 OK |
| Functions `node --test` | **25/25 pass** |
| `TESTAR-rules-brechas.cjs` (emulador, rules corrigidas) | **80/80 TUDO OK** |
| `TESTAR-rules-usuarios.cjs` | **21/21 TUDO OK** |
| `TESTAR-rules-emulador.cjs` | **27/27 passaram** |
| `TESTAR-storage-emulador.cjs` (emulators:exec, rules corrigidas) | **37/37 TUDO OK** |
| `TESTAR-cliente-selecao.cjs` | **6/6 TUDO OK** |
| `VALIDAR-imports-navegador.cjs` | 52 arquivos, 0 pendências |
| `flutter pub get` | OK |
| `flutter analyze` | **0 errors, 0 warnings, 86 infos** (todos cosméticos pré-existentes: `withOpacity` deprecado, `sort_child_properties_last` — sem risco funcional) |
| `flutter test` | **95/95 passaram** (94 anteriores + 1 novo de MIME Office) |
| `flutter build apk --debug` | ✅ gerado (caminho na seção 6) |

Cobertura mínima do §3 do prompt: isolamento cliente/gestor por UID, docs
legados sem campos novos, allowlist do técnico (não altera pagamento/margem/
comissão/despesa), fluxos do financeiro, `privado`/`valorInterno` invisíveis ao
cliente, Storage A↛B no layout novo, fallback legado documentado, chat com
anexo e falha parcial, desativação repetida, primeiro acesso por CPF+e-mail+
senha, CPF duplicado seguro, notificações novas e legadas — tudo coberto pelas
suítes acima (brechas Fases 1+2+3 + usuarios + emulador + storage + Functions).
Índices: nenhuma query do app exige índice composto (todas só-igualdade ou
orderBy de campo único — verificação query a query na matriz); as queries do
painel dependem dos 8 índices já listados em `firestore.indexes.json`.

## 4. Matriz de contrato — divergências e destino

Corrigidas nesta etapa (arquivos originais):
1. **MIME Office** (picker do app/painel oferecia doc/docx/xls/xlsx; rules
   rejeitavam) → rules + `mime_utils.dart`.
2. **`senderId` × `senderUid`** (app nunca marcava mensagem do painel como
   lida) → dual-write no `chat.js`.
3. **`lida: true` fixo no painel** (badge do app sempre 0) → `lida: false` +
   marcador do painel ignora mensagens internas.
4. **`ehDonoDaOSPorId` não-defensivo** (cliente via O.S. legada mas não abria o
   chat) → firestore.rules.
5. **Storage do layout novo não aceitava `clienteUidPacote` como dono** (upload
   de anexo em filha de pacote negado p/ técnico) → storage.rules.
6. **Exclusão de cliente deixava `clientesApp/` órfão** → clientes-lista.js.

Documentadas (comportamento intencional ou feature futura — NÃO alteradas):
- Reserva de CPF gravável só por admin/financeiro: técnico não cria cliente COM
  CPF (fail-closed deliberado da Correção Final; sem CPF funciona).
- Filha de pacote invisível nas listas do app (design: `clienteUid` null de
  propósito; `clienteUidPacote` cobre leitura pontual/chat/storage).
- Painel/Functions ainda NÃO criam notificação `app_v1` para o cliente
  (`montarNotificacaoApp` pronto e sem chamador) e NÃO existe emissor de push
  (`admin.messaging()` ausente) — notificações do app seguem locais (listeners).
- `ordensServico/*/tokens` sem escritor no app (contrato preparado, P5).
- `servicosVisiveis` produzido pelo painel e ainda não consumido pelo app.
- `operacoesUpload.clienteUid`: app grava uid de quem envia (exigência das
  rules p/ não-staff); painel grava uid do dono — unificar semântica quando a
  reconciliação for implementada.
- `cpfCnpjNormalizado` e `usuariosInscritos` sem consumidor (inofensivos).

## 5. Dry-runs — contagem e classificação (produção somente leitura)

| Script | Resultado |
|---|---|
| `BACKFILL-clienteUid-global.js` (fail-closed, simulação) | AUTOMATICO 0 · AMBIGUO 0 · SEM_CADASTRO 1140 · CONFLITO 0 · NOOP 279 → produção já vinculada; restante é de clientes sem conta |
| `PLANO-clienteId-fazendas-os.js` | AUTOMATICO 1068 · AMBIGUO 1 (VILSON J. KLEINUBING, CPF em 2 cadastros) · SEM_CADASTRO 123 · **CONFLITO 3** (fazendas "ROBERTO/HERLON/IVANEUDE ... UNIÃO" com `clienteId` divergente do nome — decisão humana) · NOOP 224 |
| `PLANO-notificacoes-legadas.js` | 171 docs: app_v1 0 · legado_app 33 (carimbo-espelho opcional) · invalido/sem userId 138 (notificações antigas do PAINEL, destinatario=admin — o app não as lê; candidatas a limpeza manual) |
| `MIGRAR-margem-pacotes-privado.js` | 1 pacote + 3 filhas a migrar; nada gravado |
| `CORRIGIR-filhas-pacote-clienteUid.js` | 3 filhas, todas já corretas; 0 gravações |
| `BACKFILL-reservas-cpf.js` | 565 reservas JÁ EXISTEM e corretas · a criar 0 · sem documento válido 2 → **as reservas já foram aplicadas em produção em algum momento anterior a esta sessão** |
| `vincular-clienteUid-nas-OS.js` | 241 O.S. casadas, 0 a gravar (3 filhas já com `clienteUidPacote`) |
| `vincular-clienteUid-nas-fazendas.js` | 616 fazendas: 38 corretas, 0 a gravar, 0 ambíguas |
| `vincular-clienteUid-nas-mensagens.js` | 52 mensagens: 11 corretas, 0 a gravar, 41 de O.S. sem uid (clientes sem conta) |
| `MANIFESTO-storage-novo.js` | 5000 arquivos listados sob `clientes/`; anexos de chat: AUTOMATICO 1 · SEM_REFERENCIA 1 · SEM_UID 2 · fora do padrão de chat 3663; manifesto origem→destino em `_MANIFESTO-storage-novo.json`. **Rollback:** migração será CÓPIA (nunca move) — desfazer = apagar somente os destinos listados; a leitura do legado permanece. |

Logs completos: `scratchpad da sessão\dryrun-*.log`.

## 6. APK para instalação por cabo

```
C:\agrogeo_brasil_app\build\app\outputs\flutter-apk\app-debug.apk
```
Build **debug** (inclui as correções desta etapa), versionName 1.0.5 /
versionCode 16. Nada foi instalado por ADB. Se algum canal nativo se comportar
diferente do release, gerar `flutter build apk --release` (keystore
`agrogeo_keystore.jks` já configurada) — não gerei appbundle (proibido nesta etapa).

## 7. Roteiro de teste manual no celular

1. Instalar o APK por cabo (Configurações → permitir fonte). *Esperado: instala e abre.*
2. Primeiro acesso com CPF + e-mail + senha. *Esperado: conta criada e painel aberto.*
3. Logout e novo login. *Esperado: sem erro; notificações reinicializadas.*
4. Abrir fazendas → O.S. → situação → acordos → chat. *Esperado: só dados do próprio cliente; valores iguais aos do painel.*
5. Entrar com conta de GESTOR. *Esperado: só O.S. do seu `gestorId`; nada do passo 4 vaza.*
6. Receber/abrir notificação (mensagem nova do painel). *Esperado: badge conta; abrir marca como lida (correção desta etapa).*
7. Baixar PDF e salvar em Downloads. *Esperado: arquivo aparece em Downloads (canal religado); nome repetido não sobrescreve.*
8. No site, baixar um GeoPDF e "Abrir com AGROGEO BRASIL". *Esperado: importa e abre o mapa.*
9. Repetir o passo 8 DESLOGADO e concluir o login. *Esperado: aviso de pendência; importa sozinho após login.*
10. Confirmar que o GeoPDF pendente abre UMA única vez (reabrir o app não duplica). *Esperado: dedup por SHA-256.*
11. Modo avião → fechar e reabrir o app. *Esperado: painel abre com perfil salvo (não trava em erro).*
12. Abrir mapa local, GPS/UTM, medir área, salvar medição, exportar/importar KML. *Esperado: tudo offline.*
13. Receber PDF/KML pelo WhatsApp (octet-stream) e "Abrir com". *Esperado: importa normalmente.*
14. Trocar de usuário no mesmo aparelho. *Esperado: mapas locais de A invisíveis para B.*
15. Reiniciar o aparelho e repetir uso offline. *Esperado: mapas e medições persistem.*
Extra (chat): enviar anexo .docx/.xlsx pelo chat **após publicar o storage.rules novo**. *Esperado: sobe (gap Office corrigido). Antes da publicação: texto funciona, anexo mostra aviso.*

## 8. Pendências que exigem macOS, credenciais ou ação online

1. **iOS (exige macOS/Xcode):** bundle id placeholder
   (`com.example.agrogeoBrasilAppMain`), sem `GoogleService-Info.plist`, sem
   bloco iOS em `firebase_options.dart` (rodar `flutterfire configure`), APNs/
   push por configurar. Já corretos: permissão de localização, document types
   PDF/KML, canal `incoming_files` no AppDelegate. NADA de iOS foi validado.
2. **Revogar o token do GitHub** (removido do remote local; revogação no site
   do GitHub pendente de autorização).
3. **Unificar o CPF duplicado** (VILSON JOSE KLEINUBING, cadastros
   `XDL1j8IPXwtYj5n281l7` e `vglWdyhppPWbCQFFV4Xz`) — script
   `RESOLVER-cpf-duplicado.js` pronto; é o passo 0.1 do checklist de deploy.
4. **Decidir os 3 CONFLITOS de `clienteId`** nas fazendas "UNIÃO" (seção 5).
5. Push real do painel→app: implementar produtor (Function com
   `admin.messaging()` + `montarNotificacaoApp`) — feature futura.

## 9. Sequência futura de publicação (NÃO executada) — com rollback e sinais

| # | Passo | Rollback | Sinal de sucesso / falha |
|---|---|---|---|
| 1 | Rotação de credencial (revogar token GitHub; rotacionar `serviceAccountKey.json` se exposto) | gerar nova chave | login/`gcloud` seguem funcionando; falha = 401 nos scripts |
| 2 | Backup final (export Firestore + `rules-producao-backup-*`) | n/a (é o rollback dos demais) | arquivos de export presentes |
| 3 | Migrações aprovadas: 0.1 CPF duplicado → conferir reservas (já existem 565) → `MIGRAR-margem-pacotes-privado.js --aplicar` (1 pacote/3 filhas) | restaurar campos a partir do log do dry-run | painel exibe pacote normal; app não mostra margem |
| 4 | `firebase deploy --only functions` | redeploy da pasta `functions-producao-backup-2026-07-31...` | callables respondem; conclusão de trabalho sincroniza status |
| 5 | Índices (`firebase deploy --only firestore:indexes`) | remover índices novos | consolas sem erro FAILED_PRECONDITION nos relatórios |
| 6 | Regras intermediárias: `firestore.rules` + painel (Vercel) JUNTOS | `rules-producao-backup-*.rules` + rollback de deploy Vercel | suítes de fumaça manuais; clientes seguem logando |
| 7 | `storage.rules` | backup `storage.rules.BACKUP-*` | anexo novo do app sobe; upload cruzado legado bloqueável depois |
| 8 | App Android: bump de versão + appbundle em teste fechado → rollout gradual | halt rollout na Play | crash-free ≥ 99%; chat/anexo/notificação OK |
| 9 | iOS após configuração/testes em macOS | não publicar | build TestFlight OK |
| 10 | Endurecimento final: remover `allow create` do chat legado + leitura legada por nome; migração Storage pelo manifesto (cópia, nunca move) | reverter regra pontual | zero uploads no caminho legado por 30 dias antes de remover leitura |

## 9b. Verificação das regras VIVAS (adição pós-entrega, somente leitura)

Conferido em 31/07/2026 ~15:00 via API de Rules (`VERIFICAR-regras-vivas.js`,
novo, somente leitura): as regras publicadas hoje às 08:30 são a **FASE 1**
(Firestore ruleset `b6d03889`, 21,5k chars; Storage ruleset `a37da02f`, 3,4k
chars, **sem** a raiz `clientesApp/`). As regras FASE 2+3 validadas nesta
entrega (com as correções do Prompt 3) continuam **apenas locais**. Cópias das
regras vivas: `firestore.rules.VIVA-*.txt` e `storage.rules.VIVA-hoje.txt`.
Consequências até publicar a Fase 2+3 (na ordem da seção 9):
- o app NOVO (APK desta entrega) envia texto no chat normalmente, mas anexo
  novo mostra o aviso (o caminho `clientesApp/` ainda não é autorizado);
- o painel novo (commit `e81ef9e`) NÃO deve ir para a Vercel antes das rules
  Fase 2+3 (ele grava coleções que a Fase 1 não autoriza), e as rules novas não
  devem ir sem o painel novo (o painel velho grava `statusPagamento` que elas
  bloqueiam) — publicar JUNTOS, depois de Functions e índices.

## 10. Confirmação

Nenhum commit/push/merge/PR, nenhum deploy (Firebase/Vercel), nenhuma
publicação de regras/índices/Functions, nenhum upload a lojas, nenhuma
instalação por ADB e **nenhuma escrita em Firestore/Storage/Auth/Functions de
produção** foi realizada nesta etapa. Acesso à produção: somente leitura
(dry-runs e inventário). Emuladores de teste iniciados nesta sessão foram
encerrados (processos java órfãos do `emulators:exec` incluídos).
