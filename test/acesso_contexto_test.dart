// test/acesso_contexto_test.dart
//
// Garante o fail-closed do P0: contexto de gestor só existe com gestorId e
// clienteUidAlvo preenchidos; visitante não cai como cliente.

import 'package:flutter_test/flutter_test.dart';
import 'package:agrogeo_brasil_app_main/models/acesso_contexto.dart';

void main() {
  test('cliente é o default, sem gestor', () {
    const c = AcessoContexto.cliente();
    expect(c.modo, ModoAcesso.cliente);
    expect(c.ehGestor, isFalse);
    expect(c.gestorValido, isFalse);
    expect(c.modoAcesso, 'cliente');
  });

  test('visitante é modelado (não vira cliente)', () {
    const v = AcessoContexto.visitante();
    expect(v.modo, ModoAcesso.visitante);
    expect(v.ehGestor, isFalse);
    expect(v.modoAcesso, 'visitante');
  });

  test('gestorCliente exige gestorId e clienteUidAlvo não-vazios', () {
    expect(
      () => AcessoContexto.gestorCliente(gestorId: '', clienteUidAlvo: 'uid1'),
      throwsArgumentError,
    );
    expect(
      () => AcessoContexto.gestorCliente(gestorId: 'g1', clienteUidAlvo: ''),
      throwsArgumentError,
    );
    expect(
      () => AcessoContexto.gestorCliente(gestorId: 'g1', clienteUidAlvo: '  '),
      throwsArgumentError,
    );
  });

  test('gestorCliente válido expõe modo gestor e transporte legado', () {
    final g =
        AcessoContexto.gestorCliente(gestorId: 'g1', clienteUidAlvo: 'uid1');
    expect(g.ehGestor, isTrue);
    expect(g.gestorValido, isTrue);
    expect(g.gestorId, 'g1');
    expect(g.clienteUidAlvo, 'uid1');
    expect(g.modoAcesso, 'gestor'); // valor legado lido por os_chat/prefs
  });
}
