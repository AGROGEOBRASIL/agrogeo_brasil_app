// test/financeiro_app_core_test.dart
//
// Testes de contrato do FinanceiroAppCore contra as regras do motor canônico
// do painel (financeiro-core.js). Rodam em VM, sem Firebase — Timestamp é
// simulado por {seconds} e por duck-typing (_FakeTimestamp).

import 'package:flutter_test/flutter_test.dart';
import 'package:agrogeo_brasil_app_main/services/financeiro_app_core.dart';

class _FakeTimestamp {
  final DateTime _d;
  _FakeTimestamp(this._d);
  DateTime toDate() => _d;
}

void main() {
  group('criarDataLocal', () {
    test('YYYY-MM-DD ancora ao meio-dia local', () {
      final d = FinanceiroAppCore.criarDataLocal('2026-07-29');
      expect(d, DateTime(2026, 7, 29, 12));
    });

    test('DD/MM/YYYY ancora ao meio-dia local', () {
      final d = FinanceiroAppCore.criarDataLocal('29/07/2026');
      expect(d, DateTime(2026, 7, 29, 12));
    });

    test('ISO com hora', () {
      final d = FinanceiroAppCore.criarDataLocal('2026-07-29T08:30:00');
      expect(d, DateTime(2026, 7, 29, 8, 30));
    });

    test('mapa {seconds} (Timestamp serializado)', () {
      final ref = DateTime(2026, 1, 15, 12);
      final d = FinanceiroAppCore.criarDataLocal(
          {'seconds': ref.millisecondsSinceEpoch ~/ 1000});
      expect(d, ref);
    });

    test('Timestamp por duck-typing (toDate)', () {
      final ref = DateTime(2026, 3, 1, 12);
      expect(FinanceiroAppCore.criarDataLocal(_FakeTimestamp(ref)), ref);
    });

    test('null e lixo viram null', () {
      expect(FinanceiroAppCore.criarDataLocal(null), isNull);
      expect(FinanceiroAppCore.criarDataLocal('abc'), isNull);
    });
  });

  group('toDouble', () {
    test('formatos brasileiro e americano', () {
      expect(FinanceiroAppCore.toDouble('1.234,56'), 1234.56);
      expect(FinanceiroAppCore.toDouble('1234.56'), 1234.56);
      expect(FinanceiroAppCore.toDouble('R\$ 50,00'), 50.0);
      expect(FinanceiroAppCore.toDouble(10), 10.0);
      expect(FinanceiroAppCore.toDouble(null), 0.0);
    });
  });

  group('calcularReceitaOS — historicoPagamentos é a fonte de verdade', () {
    test('com histórico, soma SÓ o histórico (entrada não duplica)', () {
      final os = {
        'valorTotal': 1000.0,
        'valorEntrada': 300.0, // já está no histórico como tipo entrada
        'valorRecebido': 200.0,
        'historicoPagamentos': [
          {'tipo': 'entrada', 'valor': 300.0, 'data': '2026-01-10'},
          {'tipo': 'parcial', 'valor': 200.0, 'data': '2026-02-10'},
          {'tipo': 'agendado', 'valor': 500.0, 'data': '2026-03-10'},
        ],
      };
      // agendado nunca conta; entrada não soma de novo
      expect(FinanceiroAppCore.calcularReceitaOS(os), 500.0);
    });

    test('sem histórico, fallback legado entrada + recebido', () {
      final os = {
        'valorTotal': 1000.0,
        'valorEntrada': 300.0,
        'dataEntrada': '2026-01-10',
        'valorRecebido': 200.0,
        'dataPagamentoFinal': '2026-02-10',
      };
      expect(FinanceiroAppCore.calcularReceitaOS(os), 500.0);
    });

    test('recorte por período (regime de caixa, dia exato)', () {
      final os = {
        'historicoPagamentos': [
          {'tipo': 'entrada', 'valor': 100.0, 'data': '2026-01-10'},
          {'tipo': 'parcial', 'valor': 50.0, 'data': '2026-02-10'},
        ],
      };
      expect(
        FinanceiroAppCore.calcularReceitaOS(os,
            inicio: DateTime(2026, 2, 1), fim: DateTime(2026, 2, 28)),
        50.0,
      );
    });

    test('status "pago" com campos zerados NÃO infla o recebido', () {
      final os = {
        'valorTotal': 1000.0,
        'statusPagamento': 'pago',
        'historicoPagamentos': [
          {'tipo': 'parcial', 'valor': 400.0, 'data': '2026-01-10'},
        ],
      };
      // Bug P1d-1: o app antigo somava valorTotal (1000). O canônico soma 400.
      expect(FinanceiroAppCore.calcularReceitaOS(os), 400.0);
    });
  });

  group('valorReceberGravado', () {
    test('usa valorReceber gravado quando presente', () {
      expect(
        FinanceiroAppCore.valorReceberGravado(
            {'valorReceber': 250.0, 'valorTotal': 1000.0}),
        250.0,
      );
    });

    test('deriva de total - entrada - recebido no fallback', () {
      expect(
        FinanceiroAppCore.valorReceberGravado({
          'valorTotal': 1000.0,
          'valorEntrada': 300.0,
          'valorRecebido': 200.0,
        }),
        500.0,
      );
    });

    test('nunca negativo', () {
      expect(FinanceiroAppCore.valorReceberGravado({'valorReceber': -5.0}), 0);
    });
  });

  group('calcularVencido — régua única', () {
    final hoje = DateTime(2026, 7, 29, 12);

    test('Regra C: entregue com saldo = inadimplência integral', () {
      final os = {
        'status': 'Concluída', // com acento, normaliza
        'valorTotal': 1000.0,
        'valorEntrada': 300.0,
      };
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 700.0);
    });

    test('saldo residual <= R\$ 1,00 não é inadimplência', () {
      final os = {'valorTotal': 1000.0, 'valorRecebido': 999.5};
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 0);
    });

    test('dataPrevista futura não vence', () {
      final os = {'valorTotal': 500.0, 'dataPrevista': '2026-12-01'};
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 0);
    });

    test('dataPrevista passada sem pagamento posterior vence integral', () {
      final os = {'valorTotal': 500.0, 'dataPrevista': '2026-06-01'};
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 500.0);
    });

    test('dataPrevista pós-pagamento NÃO é prazo (falso ATRASADO)', () {
      // Houve pagamento posterior: a dataPrevista guardada é a data DESSE
      // pagamento, não um vencimento em aberto (financeiro-core.js:867-885).
      final os = {
        'valorTotal': 1000.0,
        'valorRecebido': 400.0,
        'dataPrevista': '2026-06-01',
      };
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 0);
    });

    test('parcelas: só a vencida em aberto conta, consumindo o recebido', () {
      final os = {
        'valorTotal': 900.0,
        'valorRecebido': 300.0,
        'historicoPagamentos': [
          {'tipo': 'agendado', 'valor': 300.0, 'dataPrevista': '2026-05-01'},
          {'tipo': 'agendado', 'valor': 300.0, 'dataPrevista': '2026-07-01'},
          {'tipo': 'agendado', 'valor': 300.0, 'dataPrevista': '2026-12-01'},
        ],
      };
      // 1ª parcela coberta pelos 300 recebidos; 2ª vencida (jul); 3ª futura.
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 300.0);
    });

    test('cancelada nunca vence', () {
      final os = {
        'status': 'cancelada',
        'valorTotal': 500.0,
        'dataPrevista': '2026-01-01',
      };
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 0);
    });

    test('saldo vinculado à entrega não é cobrável', () {
      final os = {
        'valorTotal': 1000.0,
        'saldoVinculadoEntrega': true,
        'valorSaldoEntrega': 1000.0,
        'dataPrevista': '2026-01-01',
      };
      expect(FinanceiroAppCore.calcularVencido(os, hoje: hoje), 0);
    });
  });

  group('derivarStatusPagamento', () {
    final hoje = DateTime(2026, 7, 29, 12);

    test('pago à vista e saldo quitado', () {
      expect(
          FinanceiroAppCore.derivarStatusPagamento({'pagoAVista': true},
              hoje: hoje),
          'pago');
      expect(
          FinanceiroAppCore.derivarStatusPagamento(
              {'valorTotal': 100.0, 'valorRecebido': 100.0}, hoje: hoje),
          'pago');
    });

    test('entregue com saldo é pendente (Regra C)', () {
      expect(
          FinanceiroAppCore.derivarStatusPagamento(
              {'status': 'finalizado', 'valorTotal': 500.0}, hoje: hoje),
          'pendente');
    });

    test('data futura é agendado', () {
      expect(
          FinanceiroAppCore.derivarStatusPagamento(
              {'valorTotal': 500.0, 'dataPrevista': '2026-12-01'},
              hoje: hoje),
          'agendado');
    });

    test('semDataDefinida é a_combinar', () {
      expect(
          FinanceiroAppCore.derivarStatusPagamento(
              {'valorTotal': 500.0, 'semDataDefinida': true}, hoje: hoje),
          'a_combinar');
    });

    test('entrada paga sem data é parcial', () {
      expect(
          FinanceiroAppCore.derivarStatusPagamento(
              {'valorTotal': 500.0, 'valorEntrada': 100.0}, hoje: hoje),
          'parcial');
    });

    test('entrada + marco aguardando conclusão é parcial', () {
      final os = {
        'valorTotal': 1000.0,
        'valorEntrada': 300.0,
        'historicoPagamentos': [
          {
            'tipo': 'agendado',
            'gatilho': 'conclusao_filha',
            'statusMarco': 'aguardando',
            'dataPrevista': null,
            'valor': 700.0,
          },
        ],
      };
      expect(
          FinanceiroAppCore.derivarStatusPagamento(os, hoje: hoje), 'parcial');
    });
  });

  group('predicados', () {
    test('isCancelada aceita variações', () {
      expect(FinanceiroAppCore.isCancelada({'status': 'Cancelada'}), isTrue);
      expect(FinanceiroAppCore.isCancelada({'status': 'cancelado'}), isTrue);
      expect(FinanceiroAppCore.isCancelada({'status': 'ativa'}), isFalse);
    });

    test('osEstaEntregue normaliza acentos', () {
      expect(FinanceiroAppCore.osEstaEntregue('Concluída'), isTrue);
      expect(FinanceiroAppCore.osEstaEntregue('finalizado'), isTrue);
      expect(FinanceiroAppCore.osEstaEntregue('em andamento'), isFalse);
    });

    test('isFilhaPacote pelas três marcas', () {
      expect(FinanceiroAppCore.isFilhaPacote({'ehFilhaPacote': true}), isTrue);
      expect(FinanceiroAppCore.isFilhaPacote({'osPaiId': 'abc'}), isTrue);
      expect(
          FinanceiroAppCore.isFilhaPacote({'statusPagamento': 'via_pacote'}),
          isTrue);
      expect(FinanceiroAppCore.isFilhaPacote({}), isFalse);
    });
  });
}
