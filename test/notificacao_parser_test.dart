// test/notificacao_parser_test.dart
//
// Prompt 2 — parsing tolerante das notificações do app: contrato novo
// `app_v1` (Prompt 1) e os DOIS formatos legados (app antigo com
// Timestamp/read; painel com campos em português e lida), sem crash com
// campos ausentes, null ou de tipo errado.

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/models/notificacao_app.dart';

/// Simula um Timestamp do Firestore (o parser usa duck-typing em toDate()).
class _FakeTimestamp {
  final DateTime valor;
  _FakeTimestamp(this.valor);
  DateTime toDate() => valor;
}

void main() {
  group('contrato novo app_v1', () {
    test('lê todos os campos do contrato', () {
      final n = NotificacaoApp.fromMap('n1', {
        'contrato': 'app_v1',
        'userId': 'uid1',
        'read': false,
        'lida': false,
        'createdAt': {'seconds': 1753900000},
        'title': 'Nova mensagem de João',
        'body': 'Segue o documento.',
        'type': 'new_message',
        'osId': 'os123',
        'clienteId': 'cli456',
        'dados': {'fazenda': 'Santa Fé'},
      });

      expect(n.title, 'Nova mensagem de João');
      expect(n.body, 'Segue o documento.');
      expect(n.type, 'new_message');
      expect(n.osId, 'os123');
      expect(n.clienteId, 'cli456');
      expect(n.lida, isFalse);
      expect(n.createdAt,
          DateTime.fromMillisecondsSinceEpoch(1753900000 * 1000));
      expect(n.osData['fazenda'], 'Santa Fé');
    });

    test('lida quando read OU lida é true', () {
      expect(
          NotificacaoApp.fromMap('a', {'read': true, 'lida': false}).lida, isTrue);
      expect(
          NotificacaoApp.fromMap('b', {'read': false, 'lida': true}).lida, isTrue);
      expect(NotificacaoApp.fromMap('c', {'lida': 'true'}).lida, isTrue);
    });
  });

  group('legado do app (Timestamp + read, sem lida/contrato)', () {
    test('parseia Timestamp e osData', () {
      final quando = DateTime(2026, 7, 30, 14, 30);
      final n = NotificacaoApp.fromMap('n2', {
        'userId': 'uid1',
        'osId': 'os789',
        'type': 'os_completed',
        'title': 'Ordem de Serviço Finalizada! 🎉',
        'body': 'Sua OS foi concluída.',
        'osData': {'tipoServico': 'CAR', 'fazenda': 'Boa Vista'},
        'createdAt': _FakeTimestamp(quando),
        'read': false,
      });

      expect(n.createdAt, quando);
      expect(n.lida, isFalse);
      expect(n.type, 'os_completed');
      expect(n.osData['tipoServico'], 'CAR');
    });
  });

  group('legado do painel (campos em português)', () {
    test('titulo/corpo/criadoEm/lida/tipo', () {
      final n = NotificacaoApp.fromMap('n3', {
        'titulo': 'Etapa concluída',
        'corpo': 'A etapa Vistoria foi concluída.',
        'criadoEm': '2026-07-29T10:00:00.000',
        'lida': true,
        'tipo': 'etapa_concluida',
        'ordemServicoId': 'os555',
      });

      expect(n.title, 'Etapa concluída');
      expect(n.body, 'A etapa Vistoria foi concluída.');
      expect(n.type, 'etapa_concluida');
      expect(n.osId, 'os555');
      expect(n.lida, isTrue);
      expect(n.createdAt, DateTime.parse('2026-07-29T10:00:00.000'));
    });

    test('mensagem como corpo alternativo', () {
      final n = NotificacaoApp.fromMap('n4', {
        'titulo': 'Aviso',
        'mensagem': 'Texto no campo mensagem.',
      });
      expect(n.body, 'Texto no campo mensagem.');
    });
  });

  group('robustez (campos ausentes, null e tipos mistos)', () {
    test('mapa vazio não crasha e vira não-lida sem data', () {
      final n = NotificacaoApp.fromMap('n5', {});
      expect(n.title, 'Nova notificação');
      expect(n.body, '');
      expect(n.lida, isFalse);
      expect(n.createdAt, isNull);
      expect(n.osId, isNull);
    });

    test('tipos errados não crasham', () {
      final n = NotificacaoApp.fromMap('n6', {
        'title': 123,
        'read': 'sim', // não é true → não-lida
        'createdAt': 'data inválida',
        'osId': '',
        'osData': 'não é mapa',
      });
      expect(n.title, '123');
      expect(n.lida, isFalse);
      expect(n.createdAt, isNull);
      expect(n.osId, isNull, reason: 'osId vazio vira null (não navegável)');
      expect(n.osData, isEmpty);
    });

    test('createdAt em millis numérico', () {
      final n = NotificacaoApp.fromMap('n7', {'createdAt': 1753900000000});
      expect(n.createdAt,
          DateTime.fromMillisecondsSinceEpoch(1753900000000));
    });

    test('ordenação: mais recentes primeiro, sem data no fim', () {
      final velha = NotificacaoApp.fromMap('a', {'createdAt': 1000});
      final nova = NotificacaoApp.fromMap('b', {'createdAt': 2000});
      final semData = NotificacaoApp.fromMap('c', {});

      final lista = [velha, semData, nova]
        ..sort(NotificacaoApp.compareRecentesPrimeiro);
      expect(lista.map((n) => n.id).toList(), ['b', 'a', 'c']);
    });
  });
}
