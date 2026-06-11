// lib/modules/geopdf/services/location_service.dart
//
// Acesso ao GPS via geolocator: garante permissão/serviço e expõe o stream de
// posições para plotar a localização em tempo real sobre o GeoPDF.

import 'package:geolocator/geolocator.dart';

/// Situação do GPS após a checagem de permissão/serviço.
enum GpsStatus { ready, serviceDisabled, denied, deniedForever }

class LocationService {
  LocationService._();

  /// Garante serviço ligado e permissão concedida (solicitando se preciso).
  static Future<GpsStatus> ensureReady() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return GpsStatus.serviceDisabled;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    switch (permission) {
      case LocationPermission.denied:
        return GpsStatus.denied;
      case LocationPermission.deniedForever:
        return GpsStatus.deniedForever;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return GpsStatus.ready;
      case LocationPermission.unableToDetermine:
        return GpsStatus.denied;
    }
  }

  /// Stream contínuo de posições (alta precisão, para uso em campo).
  static Stream<Position> positionStream() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
      ),
    );
  }

  /// Abre as configurações de localização do sistema.
  static Future<bool> openLocationSettings() =>
      Geolocator.openLocationSettings();

  /// Abre as configurações do app (para permissão negada permanentemente).
  static Future<bool> openAppSettings() => Geolocator.openAppSettings();
}
