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

  bool get isFallbackIdentity => provider == 'identity-fallback';

  /// True if a real or cached exchange rate is available to convert [fromCurrency]
  /// into [base] (never fabricates a 1:1 rate for different currencies).
  bool hasValidRateFor(String fromCurrency) {
    final from = fromCurrency.toUpperCase();
    if (from == base.toUpperCase()) return true;
    if (isFallbackIdentity) return false;
    final baseToFrom = rates[from];
    return baseToFrom != null && baseToFrom > 0;
  }

  /// Returns multiplier converting 1 unit of `fromCurrency` into 1 unit of `base`,
  /// or `null` if no valid/cached FX rate exists for different currencies.
  double? strictRateToBase(String fromCurrency) {
    final from = fromCurrency.toUpperCase();
    if (from == base.toUpperCase()) return 1.0;
    if (isFallbackIdentity) return null;
    final baseToFrom = rates[from];
    if (baseToFrom == null || baseToFrom <= 0) return null;
    return 1.0 / baseToFrom;
  }

  /// Returns multiplier converting 1 unit of `fromCurrency` into 1 unit of `base`.
  double rateToBase(String fromCurrency) => strictRateToBase(fromCurrency) ?? 1.0;
}

class InviteLinkResult {
  const InviteLinkResult({
    required this.token,
    required this.tripId,
    required this.expiresAt,
    required this.maxUses,
    required this.invitePath,
    this.createdAt,
    this.reused = false,
  });

  final String token;
  final String tripId;
  final String? createdAt;
  final String expiresAt;
  final int maxUses;
  final String invitePath;
  final bool reused;

  DateTime? get expiresAtDate => DateTime.tryParse(expiresAt);

  bool get isExpired {
    final exp = expiresAtDate;
    if (exp == null) return false;
    return !DateTime.now().toUtc().isBefore(exp.toUtc());
  }

  /// Human-readable remaining validity tag (e.g. "ACTIVE · EXPIRES IN 23H 45M").
  String get remainingValidityBadge {
    final exp = expiresAtDate;
    if (exp == null) return 'ACTIVE · EXPIRES IN 24 HOURS';
    final remaining = exp.toUtc().difference(DateTime.now().toUtc());
    if (remaining <= Duration.zero) return 'EXPIRED';
    final totalMinutes = remaining.inMinutes;
    if (totalMinutes >= 23 * 60 + 55) return 'ACTIVE · EXPIRES IN 24 HOURS';
    final hours = remaining.inHours;
    final mins = remaining.inMinutes % 60;
    if (hours > 0 && mins > 0) {
      return 'ACTIVE · EXPIRES IN ${hours}H ${mins}M';
    }
    if (hours > 0) {
      return 'ACTIVE · EXPIRES IN ${hours}H';
    }
    final safeMins = mins < 1 ? 1 : mins;
    return 'ACTIVE · EXPIRES IN ${safeMins}M';
  }
}

class AcceptInviteResult {
  const AcceptInviteResult({
    required this.joined,
    required this.alreadyMember,
    required this.tripId,
    required this.tripTitle,
    this.isOwner = false,
    this.role = 'editor',
  });

  final bool joined;
  final bool alreadyMember;
  final bool isOwner;
  final String role;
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

abstract class InviteRepository {
  Future<InviteLinkResult?> getActiveInvite(String tripId);
  Future<InviteLinkResult> createInvite(String tripId);
  Future<AcceptInviteResult> acceptInvite(String token);
  Future<void> revokeTripInvites(String tripId);
}

class LiveInviteRepository implements InviteRepository {
  LiveInviteRepository(this._api);

  final PlanoraApiClient _api;

  InviteLinkResult _parseInvite(Map<String, dynamic> data, String fallbackTripId) {
    return InviteLinkResult(
      token: (data['token'] as String?) ?? '',
      tripId: (data['tripId'] as String?) ?? fallbackTripId,
      createdAt: data['createdAt'] as String?,
      expiresAt: (data['expiresAt'] as String?) ?? '',
      maxUses: (data['maxUses'] as num?)?.toInt() ?? 10,
      invitePath: (data['invitePath'] as String?) ?? '',
      reused: (data['reused'] as bool?) ?? false,
    );
  }

  @override
  Future<InviteLinkResult?> getActiveInvite(String tripId) async {
    final json = await _api.getJson(
      '/api/v1/invites/trip/${Uri.encodeComponent(tripId)}',
    );
    final rawData = json['data'];
    if (rawData is! Map<String, dynamic>) return null;
    final parsed = _parseInvite(rawData, tripId);
    if (parsed.token.isEmpty || parsed.isExpired) return null;
    return parsed;
  }

  @override
  Future<InviteLinkResult> createInvite(String tripId) async {
    final json = await _api.postJson(
      '/api/v1/invites',
      body: {'tripId': tripId},
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return _parseInvite(data, tripId);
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
      isOwner: (data['isOwner'] as bool?) ?? false,
      role: (data['role'] as String?) ?? 'editor',
      tripId: (data['tripId'] as String?) ?? '',
      tripTitle: (data['tripTitle'] as String?) ?? 'Collaborative Trip',
    );
  }

  @override
  Future<void> revokeTripInvites(String tripId) async {
    await _api.deleteJson(
      '/api/v1/invites/trip/${Uri.encodeComponent(tripId)}',
    );
  }
}
