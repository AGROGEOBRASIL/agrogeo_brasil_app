# AUDITORIA — App x Painel: acesso, financeiro, O.S. Composta e projeção pública

Data: 29/07/2026
Escopo: `C:\agrogeo_brasil_app\lib` (app Flutter) e
        `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\painel-agrogeo-main` (painel web, HEAD 540f2c2)
Rules canônicas: `Downloads\agrogeo painel\backup-firestore\firestore.rules` (fora dos dois repositórios)
Método: leitura estática verificada linha a linha. Nada foi executado, alterado ou testado em runtime.
Fora do escopo de qualquer correção: fluxo de auto-cadastro
(`cadastro_page.dart`, `primeiro_acesso_page.dart`, `login_page.dart`, Cloud Function `criarAcessoCliente`).

---

## 1. Sumário executivo

| # | Problema | Gravidade | Onde |
|---|---|---|---|
| P0 | Gestor-cliente vê O.S. de outros clientes | Alta — vazamento ativo | app |
| P1 | Cliente lê `valorInterno` das filhas de pacote | Alta — dado gerencial exposto | painel + rules |
| P1b | `visibilidadeCliente` não controla nada | Alta — controle inexistente | app |
| P1d | Financeiro do app diverge do motor canônico (5 bugs) | Alta — números errados p/ o cliente | app |
| P2 | Consultas por CPF/nome que as rules negam | Média — código morto | app |
| P3 | Totais do gestor divergem do painel | Média | app |
| P4 | Diagnóstico pesado rodando em produção | Baixa — custo/PII | app |
| P5 | Regra de `tokens` nas rules pode estar quebrando FCM | Alta — verificar em produção | rules |

---

## 2. P0 — Vazamento entre clientes do mesmo gestor

### Evidência

`lib\screens\gestor_fazendas_page.dart:130-131`
```dart
final chaveDono = clienteUid.isNotEmpty ? clienteUid : nomeCliente;  // fallback por NOME
final chave = '$chaveDono|$fazenda';
```

`lib\screens\gestor_fazendas_page.dart:138`
```dart
clienteUid: clienteUid.isEmpty ? null : clienteUid,   // vira null
```

`lib\screens\gestor_fazendas_page.dart:187-190` — contexto construído inline na tela,
fora do core, com `clienteUidAlvo` podendo ser null.

Os três consumidores tratam null como liberação total:
- `lib\screens\ordens_servico_departamento_page.dart:65-67`
- `lib\screens\acordos_e_pagamentos.dart:150-152`
- `lib\screens\situacao_fazenda_page.dart:127-131`

```dart
final donoOk = alvo == null || alvo.isEmpty || (data['clienteUid'] ?? '').toString() == alvo;
```

### Impacto

Uma O.S. legada sem `clienteUid` faz o card nascer com `clienteUidAlvo == null`.
A partir daí o gestor vê **todas as O.S. de todos os clientes dele** que tenham
fazenda de mesmo nome. O agrupamento por `nomeCliente` ainda funde donos homônimos.

Efeito colateral já visível hoje: proprietário com O.S. **com e sem** `clienteUid`
gera **dois cards** para a mesma fazenda, com totais repartidos entre eles.
Após a correção, sobra um card só e os totais **caem** (o legado sem UID sai) —
comunicar antes, senão vira chamado de suporte.

### Como corrigir

1. `lib\models\acesso_contexto.dart:12-30` — o modo gestor só pode existir com
   `gestorId` e `clienteUidAlvo` preenchidos. Duas opções:
   - **preferida:** tipos selados (Dart 3.7 disponível, `pubspec.yaml:7`);
   - alternativa: campos anuláveis + construtor nomeado com validação.

   NÃO tornar os campos globalmente não-anuláveis: `AcessoContexto.cliente()`
   (linhas 24-27) precisa deixá-los nulos.

   ATENÇÃO: `assert` é removido em release build. O guard de runtime em cada
   tela é obrigatório, não redundante.

2. Cobrir **três** modos. `DadosAcessoUsuario.modoAcesso`
   (`lib\services\acesso_usuario_service.dart:39-40`) emite
   `'visitante' | 'gestor' | 'cliente'`, mas `AcessoContexto` só modela dois —
   visitante cai no default `cliente()`. Severidade baixa (as queries de cliente
   filtram pelo próprio uid do visitante e voltam vazias), mas é falha por
   omissão a fechar no refactor.

3. Trocar a string `'gestor'` por enum. Hoje ela é gerada em
   `acesso_usuario_service.dart:40` e comparada em `acesso_contexto.dart:29`.
   Renomear só de um lado desliga o modo gestor **sem erro de compilação**.
   Nome lógico alvo: `gestor_cliente`.

4. Fábrica única no core (`AcessoUsuarioService`), algo como
   `contextoParaFazenda({required clienteUid, required fazenda})`, que **recusa**
   `clienteUid` vazio. Telas nunca constroem contexto. Há um único call site do
   modo gestor hoje (`gestor_fazendas_page.dart:187-190`).

5. Fail-closed nos três filtros: sem alvo válido, não exibe nada.

6. Remover o fallback por nome (linha 130). Grupo sem `clienteUid` não vira card
   navegável.

7. Levar os filtros para a query (`gestorId` + `clienteUid` + `fazenda`).
   **Correção importante a relatórios anteriores:** isso NÃO exige índice
   composto novo. Consultas só com filtros de igualdade são atendidas pelo
   Firestore mesclando índices de campo único; índice composto só seria
   necessário se a query ganhasse `orderBy`/range (o app ordena em memória).
   Obs.: o índice existente em `firestore.indexes.json` é sobre o campo legado
   `cliente` + `fazenda` + `departamentoRelacionado` — nem o caminho atual do
   cliente depende dele.

8. O core persiste o modo em SharedPreferences (`salvar`, linha 160), mas
   `painel_page.dart:146-147` re-resolve o acesso a cada carga do painel (prefs
   são fallback offline) — a defasagem após correção server-side é de uma
   abertura de app, não de um ciclo de login. Versionar o esquema de acesso no
   cache é boa higiene, não pré-requisito.

---

## 3. P1 — Dados gerenciais do pacote expostos ao cliente

### Evidência

`painel\scripts\os-composta.js:449` (função `montarObjetoOSFilha`, linhas 438-518):
```js
clienteUid: d.clienteUid || null,   // filha herda o uid REAL do cliente
```
`painel\scripts\os-composta.js:509`:
```js
valorInterno: _round2(s.valorInterno),
```

E no PAI (legível pelo cliente): `margemPacote` (`:421`), `totalDistribuido`
(`:420`) e `logDistribuicao` com nome de quem fez cada ação (`:425-434`).

`firestore.rules:71-73` — `ehDonoDaOS()` libera o **documento inteiro** por
`clienteUid`. Não há projeção de campos em Firestore rules.

`lib\` — grep por `visibilidadeCliente|valorInterno|ehPacote|margemPacote`:
**zero ocorrências**. O app nunca lê o campo de visibilidade.

### Impacto

O cliente consegue ler `valorInterno` (fatia gerencial) de cada serviço do pacote
e os campos gerenciais do pai. Os modos `total` / `servicos` / `detalhado`
gravados em `os-composta.js:422` são hoje apenas preferência registrada — não
protegem nada. Nota: o texto do próprio painel (`os-composta.html:528`) declara
que no modo `detalhado` o cliente vê os valores internos — ou seja, `valorInterno`
é o valor autorizado a exibir NESSE modo; o vazamento é nos modos `total`/`servicos`
e nos campos do pai.

### Como corrigir

Sequência obrigatória (não inverter):

**Fase A — projeção pública no pai.** Criar `servicosVisiveis` no documento pai,
contendo no mínimo:
```
servicoIdPublico, nome, tipoServico, departamentoRelacionado,
status, progresso, prazoEntrega
valorExibidoCliente   (SOMENTE no modo "detalhado")
```
Nunca incluir: `valorInterno` (fora do detalhado), responsável interno,
instruções internas, margem, comissão, auditoria.

`tipoServico` e `departamentoRelacionado` são obrigatórios porque
`lib\screens\situacao_fazenda_page.dart:133` indexa por `tipoServico`, e o pai
tem `tipoServico: "Pacote"` (`os-composta.js:389`). Sem eles a Situação da
Fazenda quebra na Fase B.

Sincronizar a projeção em **todos** os pontos que mexem em filha:
`os-composta.js` — `criarPacoteOS:766`, `_atualizarCachesPai:845-860`,
`adicionarServicoAoPacote:948`, `removerServicoDoPacote:1008`,
`converterFilhaEmAvulsa:1092`, `cancelarPacote:1182`, `excluirPacote:1234`,
`sincronizarProgressoPacote:1247`; e `andamento-trabalhos.js:3082` (progresso/conclusão).
Centralizar dentro de `_atualizarCachesPai` cobre 6 dos 8 de uma vez.

**Regra de ausência (importante):**
- `visibilidadeCliente` ausente ⇒ `total`
- `servicosVisiveis` ausente ⇒ **nenhuma filha visível**

Nunca "fallback para o comportamento atual" — o comportamento atual é justamente
listar as filhas.

**Fase B — app deixa de listar filhas.** Promover o helper já existente
`lib\screens\acordos_e_pagamentos.dart:604-609` (`_isFilhaDePacote`) para uso
compartilhado e aplicá-lo em `ordens_servico_departamento_page.dart:56-70`,
`situacao_fazenda_page.dart:122-141`, `minhas_fazendas_page.dart:95/115`,
`painel_page.dart:258/265`.

Antes de cortar, resolver **chat e etapas**, que são subcoleções POR O.S.:
- `lib\services\os_service.dart:154-163` — `ordensServico/{osId}/etapas`
- `firestore.rules:161` — `ordensServico/{osId}/mensagens/{msgId}`

Abrir o pai no lugar da filha **mistura conversas de serviços diferentes** e
perde as etapas. Precisa de projeção/regra própria.

**Fase C — corte final.** Remover `clienteUid` das filhas e mover
`valorInterno`, `margemPacote`, `totalDistribuido`, `logDistribuicao` e dados de
comissão para `osInterno/{osId}` (coleção de topo, staff-only — subcoleção
dentro de `ordensServico` não funciona com o wildcard `{sub=**}` atual).

Leitores do painel a migrar antes:
`relatorio-funcionarios.js:1245-1248` e `:3026/3037`,
`ordem-servico.js:2832` e `:4568`, `andamento-trabalhos.js:3087`.

Migração gradual: leitores com fallback → novos escritores → dry-run → testes →
migração real → só então remoção dos campos públicos.

---

## 4. P1c — Gestor-cliente não enxerga as filhas

### Evidência

`os-composta.js:451-452` grava `gestorId: null` e `gestorNome: null` na filha
(mesmo quando o pai tem gestor, `:364-365`). A conversão em avulsa também não
grava `gestorId` (`:1092-1107`).
`firestore.rules:93-97` (`ehGestorDaOS`) exige `resource.data.gestorId is string`.

### Como corrigir

**Não** copiar `gestorId` para as filhas — isso liberaria o documento inteiro,
incluindo `valorInterno`. O gestor-cliente deve consumir a mesma projeção
sanitizada do pai que o cliente. Decisão a formalizar com o painel.

---

## 5. Os três papéis de "gestor" — não confundir

| Papel | Identificação | Acesso |
|---|---|---|
| gestor-cliente / pagador | cadastro em `clientes` + `ordensServico.gestorId` | leitura + chat da O.S. vinculada |
| permissão interna `gestores` | custom claim (`firestore.rules:58`) | lê todas as O.S.; grava só `gestorId`/`gestorNome` (`:136-138`) |
| staff | claims admin/financeiro/tecnico/socio/os (`:59-67`) | total |

Ações:
- renomear `gestoresPerm()` → `gestoresPainelPerm()` nas rules;
- garantir que gestor-cliente **nunca** receba a claim interna `gestores`;
- somente staff vê margem, distribuição, comissão e auditoria;
- no app, `modoAcesso: 'gestor'` → `'gestor_cliente'` (junto com a troca por enum).

O app hoje usa **apenas** o gestor-cliente
(`lib\services\acesso_usuario_service.dart:91-112`), nunca lê a claim `gestores`.

---

## 6. P1d — Financeiro do app diverge do motor canônico (tela de Acordos)

O motor canônico é `financeiro-core.js` ("historicoPagamentos é a FONTE DE
VERDADE", `ordem-servico.js:1571-1575`). Cinco bugs confirmados em
`lib\screens\acordos_e_pagamentos.dart`:

1. **Recebido inflado por status "pago"** (`:719` + `_isPagoOS` `:590-595`):
   o resumo soma `valorTotal` inteiro quando `statusPagamento == 'pago'`.
   O painel NUNCA usa status para recebido — soma o histórico
   (`calcularReceitaOSNoPeriodo`, `financeiro-core.js:217-252`).
2. **Saldo sem histórico nem `valorReceber`** (`_saldoDevedor` `:580-585`):
   usa sempre `valorTotal − (valorEntrada + valorRecebido)`; o painel usa
   `valorReceber` gravado quando válido (`:754-763`) e a derivação canônica
   pelo histórico (`:781-786`).
3. **Régua de vencido própria** (`:242-248`, `:945-950`): só compara
   `dataPrevista` do doc. Falta: parcelas vencidas individualmente
   (`valorParcelasVencidas`, `:795-818`), Regra C (entregue com saldo =
   inadimplência integral, `:852`), teste de pagamento posterior
   (`dataPrevista` pós-pagamento NÃO é prazo — `:871-885`; o app mostra
   "ATRASADO ⚠️" falso), `LIMIAR_VENCIDO_MINIMO = 1.0` (`:824`),
   `saldoVinculadoEntrega` e marcos aguardando (`gatilho conclusao_filha`).
4. **Canceladas somem do recebido** (`_calcularResumo` `:708`): o painel
   preserva no caixa os pagamentos feitos antes do cancelamento
   (`calcularReceitaOSNoPeriodo` não filtra canceladas — deliberado).
   Excluir do contratado está certo; do recebido, não.
5. **Agendado duplicado dentro do pendente** (`:722-728`): categorias não são
   mutuamente exclusivas; faltam "vencido" e "a combinar" no resumo.

Também: `_parseData` (`:612-626`) só aceita `Timestamp` e `"yyyy-MM-dd"` —
faltam `{seconds}`, ISO com hora, `dd/MM/yyyy` (espelhar `criarDataLocal`,
`financeiro-core.js:107-151`). O `_toDouble` está OK.

**Correção estrutural: criar `lib/services/financeiro_app_core.dart`** portando
fielmente: `criarDataLocal`, `calcularReceitaOS` (histórico-primeiro com dedup
da entrada), `valorReceberGravadoOS`, `calcularVencidoOS`,
`derivarStatusPagamentoOS`, `isCanceladaOS`/`isPacote`/`isFilhaPacote`/
`osEstaEntregue`, marcos. Todas as telas calculam só por ele.

### Sobre os limiares — cuidado

São tolerâncias **distintas**, não intercambiáveis:
- **quitação ≈ R$ 0,01** — `financeiro-core.js:944`, `ordem-servico.js:263`
- **vencido/pendência = R$ 1,00** — `LIMIAR_VENCIDO_MINIMO`,
  `financeiro-core.js:824`

Apesar do nome, o limiar de R$ 1,00 já é usado como piso de **pendência** em 6
leitores do painel — `caixa.js:521,548`; `dashboard.js:1106,1187`;
`receita-os.js:465`; `relatorio-os.js:2061,2091,2097,2104`;
`andamento-trabalhos.js:2970`. Para o app bater com as telas do painel, aplicar
o mesmo piso ao pendente dos cards e do resumo.

Detalhe do histórico: o marco grava `observacoes` (plural) E `observacao`
(singular, `os-composta.js:176-177`); o app já lê os dois (`:1227`) — manter.

---

## 7. P2 — Consultas não autorizáveis (código morto)

Rules autorizam filtro apenas por `clienteUid` e `gestorId`
(`firestore.rules:129-149`). Estes métodos filtram por CPF/nome:

| Método | Definição | Call sites |
|---|---|---|
| `getOrdensServicoStreamByCpf` | `lib\services\os_service.dart:122` | **0** |
| `getFazendasStream` (por `nomeCliente`) | `lib\services\firestore_service.dart:75` | **0** |
| `getEtapasStream` | `lib\services\os_service.dart:154` | **0** |

Os dois primeiros: remoção segura.
`getEtapasStream`: **manter** — será necessário na Fase B. Marcar como reservado.

Também código morto: a tela `lib\screens\departamentos_os_page.dart` inteira
(classe nunca instanciada — inclui a guarda incoerente de CPF nas linhas
102-119 e o bloco de comentário `:285-304` com exemplo de query por nome) e
`lib\screens\fazenda_detalhes_page.dart` (query pelo campo legado `cliente`,
sem Navigator apontando para ela).

---

## 8. P3 — Divergência numérica do gestor

`lib\screens\gestor_fazendas_page.dart:142-151`
```dart
final totalPago = valorEntrada + valorRecebido;
final totalPendente = math.max(valorTotal - totalPago, 0.0);
```

1. Fórmula **crua** — a regra canônica deriva do `historicoPagamentos`.
2. O laço **não filtra O.S. cancelada** — o painel zera, o app soma para sempre.
3. Não distingue pai/filha de pacote (filha soma 0, inócuo; pai OK).

Resolve-se consumindo o `financeiro_app_core.dart` da seção 6.

---

## 9. P4 — Ruído e custo

`lib\screens\ordens_servico_departamento_page.dart:73-126`, chamado
incondicionalmente em `initState` (linha 125): `_runDetailedDiagnosis()` faz um
`.get()` **sem filtro de fazenda/departamento** de toda a carteira a cada
abertura de tela, e loga nome do cliente, fazenda e status (linhas 100-112).

Corrigir: envolver em `kDebugMode` ou remover. Afeta cliente e gestor
(leituras Firestore pagas + PII em log).

---

## 10. P5 — Regra de `tokens` pode estar quebrando as notificações FCM

`lib\screens\fcm_service.dart:189-201` grava o token do aparelho em
`ordensServico/{osId}/tokens/{uid}`. O wildcard das rules
(`firestore.rules:152-155`) dá `write` só para staff e `read` para dono/gestor —
a escrita do token pelo cliente é **negada**.

Os backups `rules-producao-backup-2026-07-22/23...` em `backup-firestore`
indicam gestão ativa de rules publicadas — ou seja, isso pode estar falhando
**hoje, silenciosamente**. Verificar num aparelho real se o doc de token é
criado; se as rules de produção contêm o wildcard, adicionar exceção para a
subcoleção `tokens` (create/update pelo próprio uid, dono/gestor da O.S.)
ANTES de qualquer nova publicação.

---

## 11. Documentação divergente da implementação (repassar ao painel)

`financeiro-core.js:1007-1008` afirma que `clienteUid` da filha é `null`, mas
`os-composta.js:449` grava o uid real (mudança deliberada, comentário
`:446-448`, para a filha aparecer nas abas de departamento do app). O bloco de
schema do `financeiro-core.js` está **desatualizado** e induz a erro.

Também: **`servicosVisiveis` não existe em lugar nenhum** do painel hoje —
é campo a ser criado, não campo existente.

---

## 12. Plano de correção sequenciado

### P0-a — instalável sem tocar em servidor
1. `AcessoContexto` selado/validado, cobrindo os três modos
2. Fábrica única no `AcessoUsuarioService`
3. Fail-closed nas três telas
4. Remoção do agrupamento por nome
5. `_runDetailedDiagnosis` fora de produção

Não exige índice, dependência nova nem mudança de rules.

### P0-b — filtros na query
Mover os filtros do gestor para a query (`gestorId` + `clienteUid` + `fazenda`).
Sem bloqueio de índice (só filtros de igualdade — ver seção 2 item 7).
Benefício: menos leituras (hoje o gestor baixa a carteira inteira em 3 telas).

### Antes de publicar o P0
Rodar em `backup-firestore` para dimensionar o impacto e escolher conta de teste:
- `AUDITORIA-cobertura-vinculo.js`
- `9-DIAGNOSTICO-fazendas-os.js`
- `B1-DRY-RUN-backfill-uid.js` (já gerou CSVs de plano em 25/06)

Depois, para migrar: `BACKFILL-clienteUid-global.js`,
`vincular-clienteUid-nas-OS.js`, `CORRIGIR-filhas-pacote-clienteUid.js`.

**Risco de sequenciamento:** se o P0 fechar o acesso sem `clienteUidAlvo` ANTES
do backfill, gestores com carteira legada perdem acesso no mesmo deploy.
Rodar a auditoria primeiro e decidir entre sair junto com o backfill ou exibir
mensagem de bloqueio explicativa.

### Motor financeiro (pode ser paralelo ao P0)
`financeiro_app_core.dart` + testes de contrato (seção 6). Só app.

### Fases A / B / C do pacote
Ver seção 3. Fase A começa no painel (projeção), B e C dependem dela.

---

## 13. Princípio de arquitetura

O filtro no app **não deve ser a fronteira de segurança**.

| Camada | Corrige sem release? | Papel |
|---|---|---|
| rules | **sim** (publicação server-side) | enforcement |
| dado (`clienteUid`, `gestorId`, `servicosVisiveis`) | **sim** (migração) | quem vê o quê |
| código Dart | não (loja + update do usuário) | UX, economia de leitura |

Hoje é o inverso: as rules liberam a O.S. inteira ao gestor e o app tenta
estreitar — por isso o bug do `clienteUidAlvo == null` vira vazamento. Decisões
que se prevê rever devem sair como **flag lida do Firestore**, não como `const`
no Dart.

---

## 14. Roteiro de teste (após P0-a)

**A. Cliente comum — regressão, nada pode mudar.** Todo o P0 está atrás de
`if (_ehGestor)`; o cliente cai no `else`. Testar: Minhas Fazendas,
Departamentos, Situação, Acordos, chat, etapas. Qualquer diferença é bug.
Efeito esperado positivo: abertura mais rápida (sem `_runDetailedDiagnosis`).

**B. Gestor-cliente — onde muda.**
- Lista de fazendas: esperar menos cards e **totais menores** (fim dos
  duplicados de `gestor_fazendas_page.dart:130-131`).
- Teste que prova o conserto: gestor com dois clientes que tenham fazenda de
  mesmo nome. Abrir a de um. Antes: apareciam as duas. Agora: só o dono correto.
- Fazenda sem `clienteUid`: card não navegável.
- Repetir nas três telas. Chat deve continuar funcionando (rules:161-165).

**C. Visitante** — conta de autocadastro sem registro em `clientes` deve
continuar restrita (GeoPDF + solicitar análise + contato), não tratada como cliente.

**D. Sessão** — logout/login reavalia o modo; painel re-resolve a cada carga.

**E. FCM** — conferir se `ordensServico/{osId}/tokens/{uid}` é criado ao abrir
o app (seção 10).

**F. O que deve CONTINUAR errado (não reportar como bug):** filhas ainda
listadas; `valorInterno` ainda legível; `visibilidadeCliente` ainda inerte;
gestor ainda sem ver filhas; totais do gestor ainda divergindo do painel
(até o motor financeiro entrar).

---

## 15. Notas de ambiente

- Build: `agrogeo_brasil_app_main` `1.0.5+16`;
  `applicationId br.com.agrogeo.agrogeo_brasil_app`
  (`android/app/build.gradle:113`); `targetSdk 35`; sem flavors.
- SDK: `>=3.7.0 <4.0.0` (`pubspec.yaml:7`) — tipos selados disponíveis.
- Testes: `test/` só com testes de GeoPDF. `dev_dependencies` tem apenas
  `flutter_test` e `flutter_lints ^6.0.0`. Testar `AcessoContexto` e o motor
  financeiro é Dart puro (sem dependência nova); testar telas exige adicionar
  `fake_cloud_firestore` ou `mockito`.
- Instalação por cabo exige **Depuração USB** ligada.
