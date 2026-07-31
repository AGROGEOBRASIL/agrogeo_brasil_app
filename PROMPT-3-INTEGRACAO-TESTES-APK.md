# PROMPT 3 — Integração final, dry-runs, emuladores e APK para teste por cabo

Execute esta etapa somente depois dos Prompts 1 e 2. Esta etapa pode corrigir problemas encontrados em qualquer um dos três projetos, mas continua proibida de publicar ou escrever em produção.

## Projetos

- Aplicativo: `C:\agrogeo_brasil_app`
- Painel: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\painel-agrogeo-main`
- Firebase: `C:\Users\luis fernando corrêa\Downloads\agrogeo painel\backup-firestore`

Leia integralmente `C:\agrogeo_brasil_app\AGENTS.md`, os relatórios finais dos Prompts 1 e 2 e todos os diffs atuais. Confirme o estado real em vez de confiar apenas nos relatórios.

## Autorizações e limites

- Você está autorizado a corrigir arquivos originais dos três projetos para resolver falhas de integração encontradas nesta etapa.
- Preserve alterações locais preexistentes e as mudanças dos Prompts 1 e 2.
- Não use comandos destrutivos de Git e não faça commit/push/merge/PR.
- Não faça deploy Firebase/Vercel, publicação de regras/índices/Functions, upload para Play/App Store nem rollout.
- Não execute migrações com escrita ou flags `--aplicar`/`--apply`.
- Não altere Firestore, Storage, Auth ou Functions de produção.
- Não instale o APK por ADB; o usuário fará a instalação manual por cabo depois.
- Consultas online opcionais devem ser exclusivamente de leitura e nunca expor segredos.

## Objetivo

Demonstrar que painel, regras, Functions e app formam um conjunto compatível, preparar migrações seguras em dry-run e gerar um APK local para o usuário testar no celular antes de qualquer publicação.

## Trabalho obrigatório

### 1. Revisão cruzada do contrato

- Produzir uma matriz final Painel → Firestore/Storage/Function → App → regra.
- Para `clientes`, `fazendas`, `ordensServico`, pacotes/filhas, mensagens, gestores, usuários, notificações e arquivos, confirmar:
  - campos criados/atualizados/lidos;
  - tipo e nulabilidade;
  - sistema responsável;
  - compatibilidade com documentos legados;
  - regra correspondente.
- Confirmar especialmente `clienteId`, `clienteUid`, `clienteUidPacote`, `gestorId`, CPF normalizado e nomes legados.
- Corrigir qualquer divergência diretamente nos arquivos originais.

### 2. Migrações — somente dry-run

- Auditar todos os scripts antes de executar.
- Nenhum script pode escrever por padrão.
- Executar somente dry-run de:
  - margem de pacote para privado;
  - filhas de pacote;
  - `clienteId` em fazendas e OS;
  - `clienteUid` em fazendas, OS e mensagens;
  - notificações legadas;
  - inventário/mapeamento do Storage novo;
  - demais scripts realmente necessários.
- Não usar `BACKFILL-clienteUid-global.js` para sobrescrever divergências. Alterá-lo para fail-closed ou substituí-lo por plano determinístico.
- Separar resultados em:
  - automático e inequívoco;
  - ambíguo/homônimo;
  - sem cadastro correspondente;
  - conflito de UID/ID;
  - no-op.
- Gerar plano de rollback e manifesto origem→destino para Storage, sem copiar ou apagar arquivos.
- Usar apenas dados locais/emulador ou leitura de produção explicitamente segura; nunca gravar.

### 3. Suíte completa de emuladores

Executar e deixar verdes testes que cubram no mínimo:

- cliente lê somente os próprios dados;
- gestor lê somente OS vinculada ao seu `gestorId` e ao proprietário selecionado;
- documentos antigos sem campos novos não causam vazamento;
- técnico/OS não altera pagamento, margem, comissão ou despesa;
- financeiro executa fluxos legítimos;
- cliente não lê `privado` nem `valorInterno`;
- cliente A não lê/escreve Storage de B no novo caminho;
- fallback antigo é somente o necessário durante transição;
- chat com texto/anexo e falhas parciais;
- desativação repetida de acesso;
- primeiro acesso normal por CPF + e-mail + senha continua funcionando;
- CPF duplicado falha de forma segura;
- notificações novas e legadas;
- índices definidos correspondem às queries reais.

Corrigir código, regras ou fixtures quando a falha revelar problema real. Não enfraquecer teste para fazê-lo passar.

### 4. Validação completa do painel

- `node --check` em todos os JavaScript alterados.
- Executar testes disponíveis de Functions e regras.
- Fazer smoke test local/emulador dos fluxos:
  - cadastrar/editar cliente;
  - criar acesso;
  - criar fazenda e OS;
  - pacote e filhas;
  - gestor;
  - pagamento/marco;
  - chat/anexo;
  - transferência;
  - desativação/exclusão;
  - notificações.
- Confirmar que nenhuma tela depende de índice não listado em `firestore.indexes.json`.
- Confirmar que o código a ser futuramente publicado está rastreável em diff, mesmo sem fazer commit agora.

### 5. Validação completa do Flutter

- `flutter pub get`.
- `flutter analyze` e registrar contagem exata.
- `flutter test` completo.
- Corrigir todos os errors e warnings relevantes; infos podem permanecer apenas se documentadas e sem risco funcional.
- Fazer build local Android de teste:
  - preferir `flutter build apk --debug` para instalação por cabo;
  - se o debug não reproduzir algum canal nativo, também gerar APK release local somente se a assinatura/configuração existente for segura;
  - não gerar appbundle para publicação nesta etapa.
- Não executar `adb install`; apenas informar o caminho absoluto do APK.
- Não marcar iOS como validado em Windows. Entregar checklist e bloqueadores reais.

### 6. Cenários manuais que o usuário executará no celular

Preparar roteiro curto, numerado e com resultado esperado:

1. instalar APK por cabo;
2. criar primeiro acesso com CPF + e-mail + senha;
3. login, logout e novo login;
4. abrir fazendas, OS, situação, acordos e chat;
5. testar conta cliente e conta gestor sem cruzamento de dados;
6. receber/abrir notificação;
7. baixar PDF e salvar em Downloads;
8. entrar no site, baixar um GeoPDF e escolher “Abrir com AGROGEO BRASIL”;
9. repetir o caso estando deslogado e concluir o login;
10. confirmar que o GeoPDF pendente abre automaticamente uma única vez;
11. ativar modo avião, fechar e reabrir o app;
12. abrir mapa local, usar GPS/UTM, medir área, salvar medição e importar/exportar KML;
13. testar PDF/KML vindo de WhatsApp como `application/octet-stream`;
14. trocar de usuário e confirmar isolamento dos mapas locais;
15. reiniciar o aparelho e repetir o uso offline.

### 7. Plano posterior de publicação — somente documento

- Listar, sem executar, a ordem futura:
  1. rotação de credencial;
  2. backup final;
  3. migrações aprovadas;
  4. Functions;
  5. índices;
  6. regras intermediárias;
  7. painel;
  8. Android em teste fechado/rollout gradual;
  9. iOS após configuração e teste em macOS;
  10. endurecimento final e remoção de legados.
- Para cada item, informar rollback e sinal de sucesso/falha.

## Entrega e condição de parada

Ao terminar, pare antes de qualquer instalação ou publicação e entregue:

1. resumo de todas as alterações dos três prompts;
2. lista absoluta dos arquivos modificados por projeto;
3. resultados exatos de testes, emuladores, análise e builds;
4. contagem e classificação dos dry-runs;
5. caminho absoluto do APK que o usuário instalará por cabo;
6. roteiro manual de teste no celular;
7. pendências que exigem macOS, credenciais ou acesso online;
8. sequência futura de deploy e rollback;
9. confirmação explícita de que produção não foi alterada.

