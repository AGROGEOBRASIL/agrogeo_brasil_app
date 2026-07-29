// lib/models/acesso_contexto.dart
//
// Contexto de acesso passado ADITIVAMENTE pelas telas internas (departamentos,
// O.S., situação, acordos) para suportar o modo GESTOR sem quebrar o cliente.
//
// - ModoAcesso.cliente (padrão): comportamento atual — filtra por
//   clienteUid == uid do próprio usuário logado.
// - ModoAcesso.gestorCliente: filtra por ordensServico.gestorId == gestorId E
//   clienteUidAlvo (dono/proprietário da fazenda aberta). Os dois são
//   OBRIGATÓRIOS: contexto de gestor sem alvo não existe (fail-closed — era o
//   vazamento P0 da auditoria: alvo null liberava a carteira inteira).
// - ModoAcesso.visitante: autocadastro sem registro em `clientes`. Não navega
//   até as telas de fazenda; modelado aqui para não cair no default de cliente.
//
// O gestor NUNCA edita valores/financeiro — só visualiza e usa o chat.

enum ModoAcesso { cliente, gestorCliente, visitante }

class AcessoContexto {
  final ModoAcesso modo;
  final String? gestorId; // clientes/{gestorId} do gestor logado
  final String? clienteUidAlvo; // dono da fazenda aberta

  const AcessoContexto._(this.modo, this.gestorId, this.clienteUidAlvo);

  /// Contexto padrão de cliente comum (sem gestor).
  const AcessoContexto.cliente()
      : modo = ModoAcesso.cliente,
        gestorId = null,
        clienteUidAlvo = null;

  /// Visitante (autocadastro sem cadastro em `clientes`).
  const AcessoContexto.visitante()
      : modo = ModoAcesso.visitante,
        gestorId = null,
        clienteUidAlvo = null;

  /// ÚNICO caminho para o modo gestor: recusa gestorId/clienteUidAlvo vazios.
  /// Telas nunca montam contexto de gestor com strings soltas.
  factory AcessoContexto.gestorCliente({
    required String gestorId,
    required String clienteUidAlvo,
  }) {
    if (gestorId.trim().isEmpty) {
      throw ArgumentError.value(
          gestorId, 'gestorId', 'modo gestor exige gestorId não-vazio');
    }
    if (clienteUidAlvo.trim().isEmpty) {
      throw ArgumentError.value(clienteUidAlvo, 'clienteUidAlvo',
          'modo gestor exige clienteUidAlvo não-vazio (fail-closed)');
    }
    return AcessoContexto._(
        ModoAcesso.gestorCliente, gestorId.trim(), clienteUidAlvo.trim());
  }

  bool get ehGestor => modo == ModoAcesso.gestorCliente;

  /// Guard de runtime das telas (assert some em release): gestor só é válido
  /// com os dois campos preenchidos. Sem isso, as telas não exibem nada.
  bool get gestorValido =>
      ehGestor &&
      (gestorId ?? '').isNotEmpty &&
      (clienteUidAlvo ?? '').isNotEmpty;

  /// Valor de transporte legado ('cliente' | 'gestor' | 'visitante') — ainda
  /// consumido como String por os_detalhes_etapas_page/os_chat e pelas prefs.
  String get modoAcesso => switch (modo) {
        ModoAcesso.cliente => 'cliente',
        ModoAcesso.gestorCliente => 'gestor',
        ModoAcesso.visitante => 'visitante',
      };
}
