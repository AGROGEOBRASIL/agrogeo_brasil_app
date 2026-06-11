# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Visão geral

`agrogeo_brasil_app_main` é o app oficial da **AGROGEO BRASIL**, um app Flutter
**já publicado em produção** (Play Store + App Store) com clientes ativos.
Qualquer mudança deve ser conservadora e aditiva — não quebrar fluxos existentes.

- Idioma do código/UI/commits: **português (pt-BR)**.
- Versão atual: ver `version:` no `pubspec.yaml` (formato `x.y.z+build`).
- `applicationId` / `namespace` Android: `br.com.agrogeo.agrogeo_brasil_app`.

## Comandos

```bash
flutter pub get                 # instalar dependências
flutter run                     # rodar em device/emulador conectado
flutter analyze                 # lint (usa flutter_lints via analysis_options.yaml)
flutter test                    # rodar todos os testes
flutter test test/<arquivo>_test.dart            # rodar um arquivo de teste
flutter test --name "<substring do nome>"        # rodar um teste específico
flutter build apk --release                      # build Android
flutter build appbundle --release                # bundle p/ Play Store (assinado por agrogeo_keystore.jks)
flutter build ios --release                      # build iOS (rodar em macOS)
```

O diretório de trabalho normalmente é `lib/`. A raiz do projeto é o pai (`..`).

## Arquitetura

App Flutter "clássico" com backend **100% Firebase**. Não há camada de arquitetura
formal nem lib de state management.

- **State management:** apenas `StatefulWidget` + `setState` e `StreamBuilder`
  ligado direto nos streams do Firestore/FirebaseAuth. **Não** usar Provider/
  Riverpod/Bloc/GetX — manter o padrão existente ao adicionar telas.
- **Navegação:** imperativa, `Navigator.push(MaterialPageRoute(...))`. **Sem rotas
  nomeadas** e **sem go_router**. Existe um `navigatorKey` global em `main.dart`
  usado só para deep-link de notificações FCM (`_navigateToOS`).
- **Entrada/auth:** `main.dart` → `AuthWrapper` (StreamBuilder em
  `authStateChanges`) → `PainelPage` (logado) ou `LoginPage`.
- **Fluxo de telas:** `PainelPage` → `FazendaDepartamentosPage` → módulos
  (`OrdensServicoDepartamentoPage` / `SituacaoFazendaPage` / `AcordosPagamentosPage`).
- **Dados do usuário:** `SharedPreferences` guarda `clienteNome` e `clienteDocId`;
  as fazendas são consultadas no Firestore por `where('cliente', isEqualTo: nome)`.
- **Organização de pastas:** `lib/screens/` (telas), `lib/services/` (Firebase, FCM,
  notificações, OS, PDF), `lib/models/` (`cliente.dart`, `imovel.dart`).
- **Padrão para novo módulo:** criar a tela em `lib/screens/` (ou `lib/modules/`
  para subsistemas maiores) e ligar via `Navigator.push` a partir de uma tela
  existente. Foi assim que "Acordos e Pagamentos" foi adicionado.

### Firebase
`firebase_core/auth/messaging`, `cloud_firestore`, `firebase_storage`,
`cloud_functions`. Coleções principais: `fazendas`, `ordensServico`, `mensagens`.
FCM com background handler em `main.dart` e `NotificationService` para notificações
locais. A licença do Syncfusion é registrada em `main()` antes de qualquer uso.

### PDF
Dois caminhos coexistem:
- `flutter_pdfview` (view nativa por path de arquivo) em `screens/pdf_viewer_screen.dart`.
- `syncfusion_flutter_pdf` + `syncfusion_flutter_pdfviewer` (gera/exibe por bytes)
  em `services/pdf_service.dart`.

### Camada nativa (Android)
`MethodChannel('agrogeo_brasil_app/downloads')` para salvar PDFs em Downloads (MediaStore).

> ⚠️ **BUG CONHECIDO (canal de download morto em produção):** existem dois
> `MainActivity.kt`. O que o Manifest carrega — `br.com.agrogeo.agrogeo_brasil_app.MainActivity`
> (casa com `namespace`/`applicationId` e o `.MainActivity` do AndroidManifest) — está
> **vazio** (`class MainActivity : FlutterActivity()`). Toda a implementação do
> MethodChannel está no arquivo `com.example.agrogeo_brasil_app_main/MainActivity.kt`,
> que **não é carregado**. Ou seja, o canal `agrogeo_brasil_app/downloads` está
> efetivamente desligado em produção. **Fix planejado como item separado** (mover a
> implementação para o MainActivity ativo). Não fazer junto do módulo GeoPDF.

## Módulo GeoPDF (em desenvolvimento — leitor offline estilo Avenza)

Leitor de GeoPDF offline: usuário importa um GeoPDF gerado no QGIS, o app lê o
georreferenciamento embutido, renderiza o mapa e mostra a posição GPS em tempo real
sobre o PDF. **Aditivo e isolado em `lib/modules/geopdf/`** — não altera telas/
serviços/estado existentes.

**Decisões aprovadas:**
- Renderização: **`pdfx`** (rasteriza a página) + **`flutter_map`** (`CRS.simple`,
  overlay de imagem + `MarkerLayer`).
- Georreferenciamento: parser **ISO32000** (`/VP → /Measure(/GEO) → /GCS, /GPTS,
  /LPTS, /Bounds`) com fallback para sidecar JSON.
- Conversão de coordenadas: **`proj4dart`**. GPS WGS84 ↔ georreferência do PDF;
  display em **UTM SIRGAS 2000** (E/N + zona detectada automaticamente) num painel
  fixo na tela do mapa, além do marcador.
- GPS: **`geolocator`** (stream). Permissões `ACCESS_FINE/COARSE_LOCATION` já estão
  no AndroidManifest; iOS precisa de `NSLocationWhenInUseUsageDescription` no Info.plist.
- Ponto de entrada: botão em `FazendaDepartamentosPage`.

**Formato real do GeoPDF do cliente** (validado em `test/modelo_geopdf.pdf`,
QGIS 3.36.1, projeto UTM 21S SIRGAS2000):
- Georreferência embutida em **EPSG:4326 (WGS84 lat/lon)** — não UTM.
- `GPTS` em ordem **(lat, lon)**; `LPTS` normalizado `[0..1]` na BBox do viewport.
- Dicionários `/VP /Measure /GEO` ficam em **texto plano** (não comprimidos) no PDF,
  então um parser por varredura/regex sobre o conteúdo é confiável para GeoPDFs do QGIS.
- UTM 21S SIRGAS2000 = **EPSG:31981** (`+proj=utm +zone=21 +south +ellps=GRS80
  +towgs84=0,0,0,0,0,0,0 +units=m +no_defs`). Zona detectada por `floor((lon+180)/6)+1`.

**Dependências do módulo:** `proj4dart`, `pdfx` (nativo), `flutter_map`, `latlong2`,
`geolocator`. iOS: `NSLocationWhenInUseUsageDescription` no Info.plist. Android:
permissões de localização já no Manifest.

**Estrutura:** `lib/modules/geopdf/{models,services,screens}/`. Convenção do mapa
(CrsSimple): `LatLng(lat=y, lng=x)` em pixels do raster, origem inf-esquerda; GPS
plotado por `lat/lon -> GeoAffine.toUV -> (u*w, v*h)`. Display UTM usa o pipeline de
ponto (`CoordinateService.toUtmSirgas2000`), independente do mapa.

**Etapas (todas implementadas — commits no branch `feature/geopdf-modulo`):**
1. ✅ Parser ISO32000 + `coordinate_service`, validados contra `modelo_geopdf.pdf`
   (`test/geopdf_corners_test.dart` imprime os cantos em UTM).
2. ✅ Import de PDF + lista de mapas (`test/geopdf_import_test.dart`).
3. ✅ Tela do mapa (`flutter_map` + raster via `pdfx`, com cache em disco).
4. ✅ GPS + marcador em tempo real + painel fixo de coordenada UTM SIRGAS 2000.

Testes do módulo rodam em VM (sem device). Render (`pdfx`) e GPS (`geolocator`)
exigem teste no aparelho.
