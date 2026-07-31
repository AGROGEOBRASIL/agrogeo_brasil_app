# PROMPT 1 — Painel, Firebase e segurança do contrato

Execute esta etapa isoladamente. Ela é a primeira de três e deve preparar o backend e o painel, sem publicar nada.

## Projetos

- Aplicativo de referência: `C:\agrogeo_brasil_app`
- Painel web a ser corrigido: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\painel-agrogeo-main`
- Functions, regras, índices, testes e migrações: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\backup-firestore`

Leia integralmente `C:\agrogeo_brasil_app\AGENTS.md` antes de agir. Leia também `AUDITORIA.md` e os relatórios disponíveis, mas confirme cada conclusão no código atual.

## Autorizações e limites

- Você está autorizado a corrigir os arquivos originais do painel e do backup Firebase.
- Preserve todas as alterações locais existentes. Os working trees estão sujos: não use `git reset`, `git checkout --`, limpeza automática ou qualquer comando destrutivo.
- Antes de editar, registre `git status`, branch, HEAD e diff dos arquivos que serão tocados.
- Use `apply_patch` para edições manuais.
- Não faça commit, push, merge, PR, deploy Vercel/Firebase ou publicação de regras/índices/Functions.
- Não execute nenhuma migração com escrita, `--aplicar`, `--apply`, update, delete ou criação em produção.
- Consultas online, se realmente necessárias, devem ser somente leitura.
- Não mostre tokens, chaves privadas nem o conteúdo de `serviceAccountKey.json`.
- Se a sandbox impedir edição fora do workspace, solicite autorização para editar os caminhos originais; não crie cópias divergentes dentro do app.

## Decisão de produto obrigatória

O primeiro acesso deve continuar simples, usando **CPF + e-mail + senha**, exatamente como hoje. Não adicionar OTP, aprovação manual, convite, SMS, verificação obrigatória ou qualquer bloqueio que dificulte o cadastro.

Pode melhorar auditoria, tratamento de concorrência, mensagens de erro, normalização de CPF, proteção contra duplicidade e registro do primeiro acesso, desde que o fluxo visível continue CPF + e-mail + senha. Não exigir internet além da já necessária para criar a conta.

## Objetivo

Fazer o painel, Functions e regras adotarem um contrato de dados aditivo e compatível com versões antigas do app, corrigindo riscos de integridade sem quebrar os fluxos operacionais.

## Trabalho obrigatório

### 1. Estado publicado e fonte de verdade

- Compare o working tree do painel com o código efetivamente servido pela Vercel por hash, somente leitura.
- Não suponha que `origin/main` seja o publicado.
- Preserve alterações locais válidas e documente conflitos ou duplicações.
- Remova credenciais incorporadas da configuração Git apenas se isso puder ser feito localmente sem perder a URL do repositório. Nunca revele a credencial. A revogação online ficará para autorização posterior.

### 2. Cloud Functions e Authentication

- Revisar e tornar `desabilitarAcessoCliente` idempotente e segura para repetição:
  - usuário já desabilitado;
  - usuário Auth inexistente;
  - cliente sem `authUid`;
  - falha depois de desabilitar Auth;
  - limpeza de tokens;
  - log de auditoria.
- Não publicar a Function; apenas deixar código e testes prontos.
- Preservar o fluxo de `criarAcessoCliente` por CPF + e-mail + senha.
- Corrigir ambiguidades perigosas de CPF duplicado: nunca selecionar silenciosamente um cadastro arbitrário com `limit(1)`. Em duplicidade, retornar erro orientando contato com a AGROGEO, sem dificultar o caso normal.
- Tornar a criação/vinculação repetível com segurança quando Auth for criado e a escrita no Firestore falhar.
- Revisar `vincularClienteUid`, `vincularFazendaNova`, `sincronizarClaimsUsuario` e `excluirUsuarioCompleto` quanto a idempotência, falhas parciais e `retry=false`.
- Corrigir comentários que prometam retry automático inexistente.
- Não criar Functions fictícias nem manter chamadas para nomes inexistentes sem implementação/teste.

### 3. Integridade financeira das OS

- Levantar todos os escritores reais de:
  - `historicoPagamentos`;
  - `statusPagamento`;
  - `comissoesExtras`;
  - `despesasExtras`;
  - `logDistribuicao`;
  - valores, margens, saldos e marcos financeiros.
- Substituir a lista negativa das regras por allowlists coerentes por perfil.
- Perfis técnico/OS não podem fabricar pagamento, mudar status financeiro, aumentar comissão ou alterar margem.
- Se o andamento operacional precisa liberar marco ou gerar efeito financeiro, implemente uma Callable/fluxo server-side validado e idempotente e adapte o painel para chamá-lo.
- Não endureça a regra antes de adaptar e testar todos os escritores locais.
- Ampliar `TESTAR-rules-brechas.cjs`: os três casos da Fase 2 devem passar como bloqueados, e os fluxos operacionais legítimos devem continuar permitidos.

### 4. Pacotes e dados privados

- Na criação e edição de pacotes, manter `margemPacote`, `totalDistribuido`, `valorInterno`, `logDistribuicao` e demais dados gerenciais exclusivamente em `ordensServico/{pai}/privado/...` ou estrutura privada equivalente.
- O documento público deve conter somente o necessário para o cliente acompanhar serviço, progresso, prazo, documentos e comunicação.
- Não confiar em `visibilidadeCliente` para ocultar campos: regras Firestore não fazem projeção de campos.
- Manter leitura do painel financeiro e relatórios internos.
- Adaptar leitores/escritores do painel de forma atômica dentro do Firestore.
- Atualizar `MIGRAR-margem-pacotes-privado.js` apenas em modo seguro e idempotente. Nesta etapa, executar somente dry-run.

### 5. Contrato canônico aditivo

Adotar, sem remover os campos antigos:

- `clienteId`: ID imutável de `clientes/{id}`, usado como vínculo de negócio;
- `clienteUid`: UID do Firebase Auth, usado para autorização quando existir;
- `clienteUidPacote`: fallback temporário para filha legada, sem virar nova fonte principal;
- `gestorId`: ID do documento `clientes/{id}` do gestor;
- nome e CPF: snapshots de exibição/pesquisa, nunca chave decisiva de relacionamento.

Corrigir criação/edição de clientes, fazendas, OS avulsas, pacotes, filhas e transferência para fazer dual-write dos identificadores novos e manter compatibilidade antiga.

- OS de cliente ainda sem conta pode ter `clienteUid == null`, mas deve sempre ter `clienteId` válido.
- Não permitir CPF duplicado por check-then-write vulnerável a concorrência. Implementar guarda transacional ou índice/reserva determinística compatível com o modelo atual.
- Transferência, renomeação e alteração de CPF não podem depender somente de nome.

### 6. Operações administrativas e órfãos

- Tornar renomeação, transferência, exclusão de cliente/fazenda/OS e chat recuperáveis após falha parcial.
- Usar batch/transação quando todas as escritas forem do Firestore.
- Para operações envolvendo Auth ou Storage, usar `operationId`, estado de operação e passos idempotentes/reconciliáveis.
- Não excluir subcoleções ou arquivos silenciosamente sem inventário e confirmação.
- Corrigir criação de documentos `usuarios` com ID aleatório quando o contrato exige UID.
- Desativar ou corrigir qualquer escritor da coleção fantasma `ordens_servico`.

### 7. Notificações e mensagens

- Definir um contrato canônico de notificação para o app, preferencialmente com `userId`, `read`, `createdAt`, `title`, `body`, `osId` e dados mínimos.
- Se notificações internas do painel tiverem finalidade diferente, usar coleção/contrato claramente separado.
- Durante a transição, manter leitura/escrita dual sem quebrar documentos antigos.
- Mensagens globais novas devem receber `clienteId` e `clienteUid` quando conhecidos, além de `osId`.
- Chat deve usar um ID de mensagem único e batch para a mensagem global, subcoleção e metadados da OS. Upload do Storage deve ter estado explícito para permitir limpeza/repetição.

### 8. Storage — preparar transição, sem migrar arquivos

- Definir novo caminho por identificadores, por exemplo `clientes/{ownerUid}/ordens/{osId}/mensagens/{messageId}/{arquivo}` e caminhos administrativos equivalentes.
- Regras novas devem impedir leitura e upload cruzado entre clientes.
- Manter compatibilidade de leitura dos caminhos antigos durante a transição; não apagar nem mover arquivos agora.
- Normalizar MIME, incluindo tratamento controlado de `application/octet-stream` quando a extensão permitida for PDF/KML.
- Preparar upload dual ou resolução de caminho compatível para o Prompt 2 adaptar o app.
- Não executar cópia/movimentação no bucket nesta etapa.

### 9. Índices

- Auditar cada query real com `where` + `orderBy` do painel.
- Atualizar `firestore.indexes.json` apenas com índices realmente exigidos.
- Verificar especialmente notificações, `ordensServico` por unidade/data e relatórios técnicos.
- Não publicar índices.

## Validação obrigatória

- Rodar `node --check` em todos os JavaScript alterados.
- Rodar testes de Functions existentes e criar testes para idempotência/falha parcial.
- Rodar todos os testes Firestore e Storage no emulador.
- Corrigir fixtures desatualizadas para que representem os payloads reais sem mascarar falhas.
- Rodar os dois scripts de pacote exclusivamente em dry-run.
- Confirmar que nenhuma consulta/escrita atingiu produção.

## Entrega e condição de parada

Ao terminar, pare sem publicar. Entregue:

1. arquivos alterados, agrupados por painel/Functions/regras/testes;
2. contrato canônico final adotado;
3. testes executados e resultados exatos;
4. riscos ou decisões ainda pendentes;
5. Functions, regras e índices que futuramente precisarão de publicação;
6. instruções concretas para o Prompt 2 consumir as mudanças;
7. confirmação de que não houve deploy nem escrita em produção.

