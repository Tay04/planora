import 'package:dio/dio.dart';
import '../../../core/network/planora_api_client.dart';

class FxRatesBundle {
  const FxRatesBundle({
    required this.base,
    required this.rates,
    required this.provider,
    required this.fetchedAt,
    this.cached = false,
  });

  final String base;
  /// `rates[target]` = how many units of `target` equal 1 unit of `base`.
  final Map<String, double> rates;
  final String provider;
  final String fetchedAt;
  final bool cached;

  /// Returns multiplier converting 1 unit of `fromCurrency` into 1 unit of `base`.
  double rateToBase(String fromCurrency) {
    final from = fromCurrency.toUpperCase();
    if (from == base.toUpperCase()) return 1.0;
    final baseToFrom = rates[from];
    if (baseToFrom == null || baseToFrom <= 0) return 1.0;
    return 1.0 / baseToFrom;
  }
}

class InviteLinkResult {
  const InviteLinkResult({
    required this.token,
    required this.tripId,
    required this.expiresAt,
    required this.maxUses,
    required this.invitePath,
  });

  final String token;
  final String tripId;
  final String expiresAt;
  final int maxUses;
  final String invitePath;
}

class AcceptInviteResult {
  const AcceptInviteResult({
    required this.joined,
    required this.alreadyMember,
    required this.tripId,
    required this.tripTitle,
  });

  final bool joined;
  final bool alreadyMember;
  final String tripId;
  final String tripTitle;
}

abstract class FxRatesRepository {
  Future<FxRatesBundle> getRates(String baseCurrency);
}

/// Live FX rates repository calling Express BFF (`GET /api/v1/currency/rates`),
/// with direct public Frankfurter fallback and in-memory 24h client cache.
class LiveFxRatesRepository implements FxRatesRepository {
  LiveFxRatesRepository(this._api);

  final PlanoraApiClient _api;
  final Dio _publicDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );
  final Map<String, ({FxRatesBundle bundle, DateTime cachedAt})> _cache = {};

  @override
  Future<FxRatesBundle> getRates(String baseCurrency) async {
    final base = baseCurrency.toUpperCase();
    final hit = _cache[base];
    if (hit != null &&
        DateTime.now().difference(hit.cachedAt) < const Duration(hours: 12)) {
      return hit.bundle;
    }

    // 1. Primary: Express BFF 24h cached multi-provider FX endpoint
    try {
      final json = await _api.getJson(
        '/api/v1/currency/rates',
        queryParameters: {'base': base},
      );
      final data = json['data'] as Map<String, dynamic>?;
      final meta = json['meta'] as Map<String, dynamic>?;
      final rawRates = data?['rates'] as Map<String, dynamic>?;
      if (rawRates != null && rawRates.isNotEmpty) {
        final parsed = <String, double>{base: 1.0};
        rawRates.forEach((k, v) {
          if (v is num && v > 0) parsed[k.toUpperCase()] = v.toDouble();
        });
        final bundle = FxRatesBundle(
          base: base,
          rates: parsed,
          provider: (meta?['provider'] as String?) ?? 'bff-fx',
          fetchedAt: (data?['fetchedAt'] as String?) ?? DateTime.now().toIso8601String(),
          cached: (meta?['cached'] as bool?) ?? false,
        );
        _cache[base] = (bundle: bundle, cachedAt: DateTime.now());
        return bundle;
      }
    } catch (_) {
      // 2. Fallback: Public Frankfurter API (free, unlimited, CORS-enabled)
      try {
        final res = await _publicDio.get<Map<String, dynamic>>(
          'https://api.frankfurter.dev/v1/latest',
          queryParameters: {'base': base},
        );
        final rawRates = res.data?['rates'] as Map<String, dynamic>?;
        if (rawRates != null && rawRates.isNotEmpty) {
          final parsed = <String, double>{base: 1.0};
          rawRates.forEach((k, v) {
            if (v is num && v > 0) parsed[k.toUpperCase()] = v.toDouble();
          });
          final bundle = FxRatesBundle(
            base: base,
            rates: parsed,
            provider: 'frankfurter-direct',
            fetchedAt: DateTime.now().toIso8601String(),
          );
          _cache[base] = (bundle: bundle, cachedAt: DateTime.now());
          return bundle;
        }
      } catch (_) {
        // Fall through to cached stale bundle if available
      }
    }

    if (hit != null) return hit.bundle;

    return FxRatesBundle(
      base: base,
      rates: {base: 1.0},
      provider: 'identity-fallback',
      fetchedAt: DateTime.now().toIso8601String(),
    );
  }
}

/// Deterministic offline FX rates used strictly in Offline Demo Mode.
class OfflineDemoFxRatesRepository implements FxRatesRepository {
  static const Map<String, double> _usdBase = {
    'USD': 1.0,
    'SGD': 1.34,
    'MYR': 4.45,
    'JPY': 152.0,
    'KRW': 1380.0,
    'THB': 34.5,
    'EUR': 0.92,
    'GBP': 0.79,
    'AUD': 1.53,
    'TWD': 32.1,
    'VND': 25400.0,
    'IDR': 15850.0,
  };

  @override
  Future<FxRatesBundle> getRates(String baseCurrency) async {
    final base = baseCurrency.toUpperCase();
    final usdToBase = _usdBase[base] ?? 1.0;
    final rebased = <String, double>{};
    _usdBase.forEach((code, usdRate) {
      rebased[code] = usdRate / usdToBase;
    });
    rebased[base] = 1.0;
    return FxRatesBundle(
      base: base,
      rates: rebased,
      provider: 'offline-demo-fx',
      fetchedAt: DateTime.now().toIso8601String(),
      cached: true,
    );
  }
}

abstract class InviteRepository {
  Future<InviteLinkResult> createInvite(String tripId);
  Future<AcceptInviteResult> acceptInvite(String token);
}

class LiveInviteRepository implements InviteRepository {
  LiveInviteRepository(this._api);

  final PlanoraApiClient _api;

  @override
  Future<InviteLinkResult> createInvite(String tripId) async {
    final json = await _api.postJson(
      '/api/v1/invites',
      body: {'tripId': tripId},
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return InviteLinkResult(
      token: (data['token'] as String?) ?? '',
      tripId: (data['tripId'] as String?) ?? tripId,
      expiresAt: (data['expiresAt'] as String?) ?? '',
      maxUses: (data['maxUses'] as num?)?.toInt() ?? 10,
      invitePath: (data['invitePath'] as String?) ?? '',
    );
  }

  @override
  Future<AcceptInviteResult> acceptInvite(String token) async {
    final json = await _api.postJson(
      '/api/v1/invites/${Uri.encodeComponent(token)}/accept',
      body: const {},
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return AcceptInviteResult(
      joined: (data['joined'] as bool?) ?? false,
      alreadyMember: (data['alreadyMember'] as bool?) ?? false,
      tripId: (data['tripId'] as String?) ?? '',
      tripTitle: (data['tripTitle'] as String?) ?? 'Collaborative Trip',
    );
  }
}

class OfflineDemoInviteRepository implements InviteRepository {
  @override
  Future<InviteLinkResult> createInvite(String tripId) async {
    final expiresAt =
        DateTime.now().add(const Duration(hours: 24)).toIso8601String();
    final token = 'demo-invite-$tripId';
    return InviteLinkResult(
      token: token,
      tripId: tripId,
      expiresAt: expiresAt,
      maxUses: 10,
      invitePath: '/invite/$token',
    );
  }

  @override
  Future<AcceptInviteResult> acceptInvite(String token) async {
    return const AcceptInviteResult(
      joined: true,
      alreadyMember: true,
      tripId: 'trip-sg-2026',
      tripTitle: 'Singapore Culinary & Heritage Walk',
    );
  }
}
