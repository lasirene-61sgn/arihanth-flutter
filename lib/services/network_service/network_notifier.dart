// providers/network_provider.dart
import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum NetworkQuality { offline, poor, stable }

final networkStatusProvider = StreamProvider<bool>((ref) {
  final connectivity = Connectivity();
  final streamController = StreamController<bool>.broadcast();

  void updateConnectionStatus(List<ConnectivityResult> results) {
    // On web, results will typically have one item.
    // If any result is not "none", we consider it online.
    final hasConnection = results.any((result) => result != ConnectivityResult.none);
    streamController.add(hasConnection);
  }

  // Listen to connectivity changes (now emits List<ConnectivityResult>)
  final subscription = connectivity.onConnectivityChanged.listen(updateConnectionStatus);

  // Seed initial value
  connectivity.checkConnectivity().then((results) {
    updateConnectionStatus(results);
  });

  ref.onDispose(() {
    subscription.cancel();
    streamController.close();
  });

  return streamController.stream;
});

final networkQualityProvider = StreamProvider<NetworkQuality>((ref) {
  final connectivity = Connectivity();
  final controller = StreamController<NetworkQuality>.broadcast();
  NetworkQuality? lastQuality;

  void emit(NetworkQuality q) {
    if (q != lastQuality && !controller.isClosed) {
      lastQuality = q;
      controller.add(q);
    }
  }

  Future<void> checkQuality(List<ConnectivityResult> results) async {
    final hasConnection = results.any((r) => r != ConnectivityResult.none);
    if (!hasConnection) {
      emit(NetworkQuality.offline);
      return;
    }

    final sw = Stopwatch()..start();
    try {
      final lookup = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 3));
      sw.stop();
      if (lookup.isEmpty || lookup.first.rawAddress.isEmpty) {
        emit(NetworkQuality.poor);
      } else if (sw.elapsedMilliseconds > 1800) {
        emit(NetworkQuality.poor);
      } else {
        emit(NetworkQuality.stable);
      }
    } on TimeoutException {
      emit(NetworkQuality.poor);
    } catch (_) {
      emit(NetworkQuality.poor);
    }
  }

  final sub = connectivity.onConnectivityChanged.listen(checkQuality);
  connectivity.checkConnectivity().then(checkQuality);

  final timer = Timer.periodic(const Duration(seconds: 12), (_) async {
    final results = await connectivity.checkConnectivity();
    await checkQuality(results);
  });

  ref.onDispose(() {
    sub.cancel();
    timer.cancel();
    controller.close();
  });

  return controller.stream;
});