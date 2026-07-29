// lib/services/financeiro_app_core.dart
//
// MOTOR FINANCEIRO DO APP — porte fiel do núcleo canônico do painel
// (painel-agrogeo-main/scripts/financeiro-core.js, v1.1.0). O painel é a
// AUTORIDADE dos dados; o app é só LEITOR. Toda tela que mostra dinheiro
// (Acordos e Pagamentos, fazendas do gestor) calcula SOMENTE por aqui, para
// bater centavo por centavo com Caixa/Dashboard/Relatórios do painel.
//
// Regras portadas (mesmos nomes do painel):
//  - criarDataLocal            "YYYY-MM-DD" ancorado ao MEIO-DIA local
//  - calcularReceitaOS         historicoPagamentos é a FONTE DE VERDADE
//                              (entrada já está no histórico — dedup por
//                              exclusividade; "agendado" nunca conta)
//  - valorReceberGravado       usa os.valorReceber quando presente
//  - calcularVencido           Regra C + parcelas vencidas + teste de
//                              pagamento posterior + LIMIAR_VENCIDO_MINIMO
//  - derivarStatusPagamento    pago | pendente | agendado | parcial | a_combinar
//
// Funções PURAS (sem I/O) — testáveis em VM (test/financeiro_app_core_test.dart).
// Timestamp do Firestore é aceito por duck-typing (toDate()), para o core não
// depender do cloud_firestore.

class FinanceiroAppCore {
  FinanceiroAppCore._();

  /// Saldo mínimo (R$) para contar como vencido/pendência — resíduo de
  /// arredondamento abaixo disso não é inadimplência (financeiro-core.js:824).
  static const double limiarVencidoMinimo = 1.0;

  /// Tolerância de quitação (1 centavo) — financeiro-core.js:944.
  static const double limiarQuitacao = 0.01;

  // Janela "toda a linha do tempo" (INICIO_DOS_TEMPOS / FIM_DOS_TEMPOS).
  static final DateTime inicioDosTempos = DateTime(1970, 1, 1);
  static final DateTime fimDosTempos =
      DateTime(2999, 12, 31, 23, 59, 59, 999);

  // ===================================================================
  // Helpers de valor e data
  // ===================================================================

  /// Aceita número ou texto nos formatos brasileiro ("1.234,56") e
  /// americano ("1234.56"). Irreconhecível vira 0.
  static double toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) {
      var s = value.trim().replaceAll('R\$', '').replaceAll(' ', '');
      if (s.isEmpty) return 0.0;
      if (s.contains(',')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      }
      return double.tryParse(s) ?? 0.0;
    }
    return 0.0;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// Converte qualquer representação de data em DateTime — semântica idêntica
  /// ao criarDataLocal do painel. "YYYY-MM-DD" e "DD/MM/YYYY" ancoram ao
  /// MEIO-DIA local (evita virada de dia por timezone).
  static DateTime? criarDataLocal(dynamic valor) {
    if (valor == null) return null;
    if (valor is DateTime) return valor;
    // Firestore Timestamp (duck-typing para não depender do cloud_firestore)
    try {
      final d = (valor as dynamic).toDate();
      if (d is DateTime) return d;
    } catch (_) {}
    // Timestamp serializado { seconds }
    if (valor is Map && valor['seconds'] is num) {
      return DateTime.fromMillisecondsSinceEpoch(
          ((valor['seconds'] as num) * 1000).toInt());
    }
    if (valor is String) {
      final iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
      if (iso.hasMatch(valor)) {
        final p = valor.split('-');
        return DateTime(
            int.parse(p[0]), int.parse(p[1]), int.parse(p[2]), 12, 0, 0);
      }
      if (valor.contains('T')) return DateTime.tryParse(valor);
      if (valor.contains('/')) {
        final p = valor.split('/');
        if (p.length == 3) {
          final dia = int.tryParse(p[0]);
          final mes = int.tryParse(p[1]);
          final ano = int.tryParse(p[2]);
          if (dia != null && mes != null && ano != null) {
            return DateTime(ano, mes, dia, 12, 0, 0);
          }
        }
      }
      return DateTime.tryParse(valor);
    }
    if (valor is num) {
      return DateTime.fromMillisecondsSinceEpoch(valor.toInt());
    }
    return null;
  }

  static DateTime? _inicioDoDia(dynamic data) {
    final d = criarDataLocal(data);
    if (d == null) return null;
    return DateTime(d.year, d.month, d.day);
  }

  static DateTime? _fimDoDia(dynamic data) {
    final d = criarDataLocal(data);
    if (d == null) return null;
    return DateTime(d.year, d.month, d.day, 23, 59, 59, 999);
  }

  /// Data dentro do período [inicio, fim] por DIA EXATO (inclusivo).
  static bool dataNoPeriodo(dynamic data, dynamic inicio, dynamic fim) {
    final d = criarDataLocal(data);
    if (d == null) return false;
    final ini = _inicioDoDia(inicio);
    final f = _fimDoDia(fim);
    if (ini == null || f == null) return false;
    return !d.isBefore(ini) && !d.isAfter(f);
  }

  // ===================================================================
  // Predicados de status
  // ===================================================================

  static String _normalizarStatus(dynamic status) {
    var s = (status ?? '').toString().toLowerCase().trim();
    const acentos = {
      'á': 'a', 'à': 'a', 'ã': 'a', 'â': 'a',
      'é': 'e', 'ê': 'e',
      'í': 'i',
      'ó': 'o', 'õ': 'o', 'ô': 'o',
      'ú': 'u', 'ü': 'u',
      'ç': 'c',
    };
    acentos.forEach((k, v) => s = s.replaceAll(k, v));
    return s;
  }

  /// O.S. cancelada (não entra em nenhuma métrica de carteira).
  static bool isCancelada(Map<String, dynamic> data) {
    final s = _normalizarStatus(data['status']);
    return s == 'cancelada' || s == 'cancelado';
  }

  /// Regra C: O.S. entregue/concluída com saldo é inadimplência integral.
  static bool osEstaEntregue(dynamic status) {
    const entregues = {
      'concluido', 'concluida', 'finalizada', 'finalizado', 'entregue', 'pago'
    };
    return entregues.contains(_normalizarStatus(status));
  }

  /// O.S. pai de pacote (cobrança mora SÓ nela).
  static bool isPacote(Map<String, dynamic> data) => data['ehPacote'] == true;

  /// O.S. filha de pacote: NUNCA recebe pagamento (cobrança no pai).
  static bool isFilhaPacote(Map<String, dynamic> data) {
    if (data['ehFilhaPacote'] == true) return true;
    if ((data['osPaiId'] ?? '').toString().isNotEmpty) return true;
    return (data['statusPagamento'] ?? '').toString().toLowerCase() ==
        'via_pacote';
  }

  /// Quitada para fins de CATEGORIZAÇÃO (aba Histórico, badge). Honra o
  /// statusPagamento gravado pelo painel; dinheiro NUNCA sai daqui — o
  /// recebido vem sempre de [calcularReceitaOS].
  static bool isPagoOS(Map<String, dynamic> data) {
    if (data['pagoAVista'] == true) return true;
    final sp = (data['statusPagamento'] ?? '').toString().toLowerCase();
    if (sp == 'pago' || sp == 'pago_a_vista') return true;
    return valorReceberGravado(data) <= limiarQuitacao;
  }

  // ===================================================================
  // Receita (regime de caixa) — historicoPagamentos primeiro
  // ===================================================================

  /// Receita efetivamente RECEBIDA da O.S. no período (default: linha do
  /// tempo inteira). Se há historicoPagamentos, soma SÓ o histórico (a
  /// entrada já está lá — dedup); senão, fallback legado por
  /// valorEntrada/valorRecebido + datas. "agendado" nunca conta.
  static double calcularReceitaOS(Map<String, dynamic> os,
      {DateTime? inicio, DateTime? fim}) {
    final ini = inicio ?? inicioDosTempos;
    final f = fim ?? fimDosTempos;
    double valor = 0;

    final historico = os['historicoPagamentos'];
    final temHistorico = historico is List && historico.isNotEmpty;

    if (temHistorico) {
      for (final pag in historico) {
        if (pag is! Map) continue;
        if (pag['tipo'] == 'agendado') continue; // não é pagamento efetivo
        final v = toDouble(pag['valor']);
        if (v <= 0) continue;
        if (dataNoPeriodo(pag['data'], ini, f)) valor += v;
      }
    } else {
      final valorEntrada = toDouble(os['valorEntrada']);
      final valorRecebido = toDouble(os['valorRecebido']);
      if (valorEntrada > 0) {
        final dataEntrada = os['dataEntrada'] ?? os['dataEmissao'];
        if (dataEntrada != null && dataNoPeriodo(dataEntrada, ini, f)) {
          valor += valorEntrada;
        }
      }
      if (valorRecebido > 0 && os['dataPagamentoFinal'] != null) {
        if (dataNoPeriodo(os['dataPagamentoFinal'], ini, f)) {
          valor += valorRecebido;
        }
      }
    }
    return valor;
  }

  // ===================================================================
  // A receber / vencido
  // ===================================================================

  /// Valor a receber GRAVADO (regra canônica): usa os.valorReceber quando
  /// presente e numérico; senão max(total − entrada − recebido, 0).
  static double valorReceberGravado(Map<String, dynamic> os) {
    final vr = os['valorReceber'];
    if (vr is num && !vr.toDouble().isNaN) {
      return vr.toDouble() < 0 ? 0 : vr.toDouble();
    }
    final total = toDouble(os['valorTotal']).clamp(0.0, double.infinity);
    final entrada = toDouble(os['valorEntrada']).clamp(0.0, double.infinity);
    final recebido = toDouble(os['valorRecebido']).clamp(0.0, double.infinity);
    return (total - entrada - recebido).clamp(0.0, double.infinity);
  }

  /// "A receber" DERIVADO do histórico (mesma base do relatório do painel):
  /// valorTotal − receita de toda a linha do tempo. Cancelada => 0.
  static double aReceberDerivado(Map<String, dynamic> os) {
    if (isCancelada(os)) return 0;
    final total = toDouble(os['valorTotal']).clamp(0.0, double.infinity);
    final recebido = calcularReceitaOS(os);
    return (total - recebido).clamp(0.0, double.infinity);
  }

  static List<Map> _parcelasAgendadas(dynamic historico) {
    final parcelas = <Map>[];
    if (historico is List) {
      for (final p in historico) {
        if (p is! Map) continue;
        if (p['tipo'] != 'agendado') continue;
        final dp = p['dataPrevista'];
        if (dp == null || dp.toString().isEmpty) continue;
        if (toDouble(p['valor']) <= 0) continue;
        parcelas.add(p);
      }
    }
    parcelas.sort((a, b) {
      final da = criarDataLocal(a['dataPrevista']);
      final db = criarDataLocal(b['dataPrevista']);
      if (da == null && db == null) return 0;
      if (da == null) return -1;
      if (db == null) return 1;
      return da.compareTo(db);
    });
    return parcelas;
  }

  /// Soma das parcelas ("agendado") JÁ VENCIDAS e em aberto: percorre em
  /// ordem de vencimento, "consome" o recebido e soma só o resíduo vencido.
  /// Marco de conclusão AGUARDANDO não tem dataPrevista — fica fora.
  static double valorParcelasVencidas(
      dynamic historico, dynamic recebido, DateTime hoje) {
    final parcelas = _parcelasAgendadas(historico);
    if (parcelas.isEmpty) return 0;
    var pago = toDouble(recebido).clamp(0.0, double.infinity);
    double vencido = 0;
    for (final p in parcelas) {
      final valor = toDouble(p['valor']);
      if (pago >= valor) {
        pago -= valor; // parcela coberta pelo recebido
        continue;
      }
      final emAberto = valor - pago;
      pago = 0;
      final dp = criarDataLocal(p['dataPrevista']);
      if (dp != null) {
        final dpMeioDia = DateTime(dp.year, dp.month, dp.day, 12);
        if (dpMeioDia.isBefore(hoje)) vencido += emAberto;
      }
    }
    return _round2(vencido);
  }

  /// Valor "A Cobrar / Vencido" (inadimplência) — RÉGUA ÚNICA do painel:
  /// Regra C; parcelas vencidas; dataPrevista só vale como prazo se NÃO houve
  /// pagamento efetivo posterior; saldo <= [limiarVencidoMinimo] não conta.
  static double calcularVencido(Map<String, dynamic> os, {DateTime? hoje}) {
    if (isCancelada(os)) return 0;
    final agora = hoje ?? _hojeAoMeioDia();

    final vr = valorReceberGravado(os);
    if (vr <= limiarVencidoMinimo) return 0;

    // REGRA C — entregue/concluída com saldo: inadimplência integral.
    if (osEstaEntregue(os['status'])) return vr;

    // Saldo vinculado à entrega ainda não é cobrável.
    final saldoEntrega = os['saldoVinculadoEntrega'] == true
        ? toDouble(os['valorSaldoEntrega']).clamp(0.0, double.infinity)
        : 0.0;
    final vrCobravel = (vr - saldoEntrega).clamp(0.0, double.infinity);
    if (vrCobravel <= 0) return 0;

    // Parcelamento: só as parcelas "agendado" vencidas em aberto.
    if (_parcelasAgendadas(os['historicoPagamentos']).isNotEmpty) {
      final vencidas = valorParcelasVencidas(
          os['historicoPagamentos'], os['valorRecebido'], agora);
      return vencidas < vrCobravel ? vencidas : vrCobravel;
    }

    // Pagamento único combinado: dataPrevista pós-pagamento NÃO é prazo.
    final recebidoPosterior =
        toDouble(os['valorRecebido']).clamp(0.0, double.infinity);
    var houvePagamentoPosterior = recebidoPosterior > 0;
    final historico = os['historicoPagamentos'];
    if (!houvePagamentoPosterior && historico is List) {
      houvePagamentoPosterior = historico.any((p) =>
          p is Map &&
          p['tipo'] != 'agendado' &&
          p['tipo'] != 'entrada' &&
          p['tipo'] != 'pago_a_vista' &&
          toDouble(p['valor']) > 0);
    }

    if (!houvePagamentoPosterior && os['dataPrevista'] != null) {
      final dp = criarDataLocal(os['dataPrevista']);
      if (dp != null) {
        final dpMeioDia = DateTime(dp.year, dp.month, dp.day, 12);
        if (dpMeioDia.isBefore(agora)) return vrCobravel;
      }
    }
    return 0;
  }

  // ===================================================================
  // Marcos de pagamento por conclusão (O.S. Composta)
  // ===================================================================

  static bool isMarcoConclusao(dynamic item) =>
      item is Map &&
      item['tipo'] == 'agendado' &&
      item['gatilho'] == 'conclusao_filha';

  static bool isMarcoAguardando(dynamic item) =>
      isMarcoConclusao(item) &&
      (item as Map)['statusMarco'] != 'liberado' &&
      (item['dataPrevista'] == null || item['dataPrevista'].toString().isEmpty);

  static double somarMarcosAguardando(dynamic historico) {
    if (historico is! List) return 0;
    double soma = 0;
    for (final p in historico) {
      if (isMarcoAguardando(p)) {
        soma += toDouble((p as Map)['valor']).clamp(0.0, double.infinity);
      }
    }
    return _round2(soma);
  }

  // ===================================================================
  // Derivação canônica do statusPagamento
  // ===================================================================

  static DateTime _hojeAoMeioDia() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, 12);
  }

  /// Próxima data cobrável em aberto (parcela agendada não coberta pelo
  /// recebido, ou dataPrevista do doc). Null = sem data.
  static DateTime? proximaDataCobravel(Map<String, dynamic> os) {
    final parcelas = _parcelasAgendadas(os['historicoPagamentos']);
    var pago = toDouble(os['valorRecebido']).clamp(0.0, double.infinity);
    dynamic proxima;
    for (final p in parcelas) {
      final v = toDouble(p['valor']);
      if (pago >= v) {
        pago -= v;
        continue;
      }
      proxima = p['dataPrevista'];
      break;
    }
    return criarDataLocal(proxima ?? os['dataPrevista']);
  }

  /// Deriva o statusPagamento canônico (mesmo vocabulário do painel):
  /// "pago" | "pendente" (inclui vencido/Regra C) | "agendado" | "parcial" |
  /// "a_combinar". Cancelada devolve o gravado (ou "pendente").
  static String derivarStatusPagamento(Map<String, dynamic> os,
      {DateTime? hoje}) {
    if (isCancelada(os)) {
      final sp = (os['statusPagamento'] ?? '').toString();
      return sp.isEmpty ? 'pendente' : sp;
    }
    final agora = hoje ?? _hojeAoMeioDia();

    final vr = valorReceberGravado(os);
    if (os['pagoAVista'] == true || vr <= limiarQuitacao) return 'pago';

    if (osEstaEntregue(os['status'])) return 'pendente'; // Regra C
    if (calcularVencido(os, hoje: agora) > 0) return 'pendente';

    final dataCobravel = proximaDataCobravel(os);
    if (dataCobravel != null) {
      final dp =
          DateTime(dataCobravel.year, dataCobravel.month, dataCobravel.day, 12);
      if (!dp.isBefore(agora)) return 'agendado';
    }

    final jaRecebido =
        toDouble(os['valorEntrada']).clamp(0.0, double.infinity) +
            toDouble(os['valorRecebido']).clamp(0.0, double.infinity);

    if (jaRecebido > 0 && somarMarcosAguardando(os['historicoPagamentos']) > 0) {
      return 'parcial';
    }
    if (os['semDataDefinida'] == true) return 'a_combinar';
    if (jaRecebido > 0) return 'parcial';
    return 'pendente';
  }
}
