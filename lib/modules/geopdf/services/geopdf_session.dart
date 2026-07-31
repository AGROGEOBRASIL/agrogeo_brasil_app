// lib/modules/geopdf/services/geopdf_session.dart
//
// Escopo de sessão do módulo GeoPDF SEM acoplar o módulo ao Firebase: o
// main.dart injeta um resolver que devolve o uid do usuário logado (ou null).
// Testes de VM injetam o próprio resolver.
//
// O escopo separa os mapas por usuário (usuário B não vê mapas do A no mesmo
// aparelho) e continua funcionando offline: o uid do FirebaseAuth persiste
// localmente entre reinicializações sem rede.

class GeoPdfSession {
  GeoPdfSession._();

  /// Resolve o uid do usuário atual; null = ninguém logado.
  static String? Function() uidResolver = () => null;

  static String? get uid => uidResolver();

  static bool get isLoggedIn {
    final u = uid;
    return u != null && u.isNotEmpty;
  }

  /// Nome de escopo usado em chaves de prefs e diretórios. 'local' é o
  /// escopo legado/sem login (compatibilidade com dados antigos e testes).
  static String get escopo {
    final u = uid;
    return (u == null || u.isEmpty) ? 'local' : u;
  }
}
