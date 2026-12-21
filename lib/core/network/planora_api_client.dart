import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../firebase/firebase_bootstrap.dart';

class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.retryable = false,
    this.statusCode,
  });

  final String code;
  final String message;
  final bool retryable;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Shared Dio HTTP client for Planora's Express TypeScript BFF (`/api/v1/*`).
/// Automatically attaches the active Firebase ID Token as `Authorization: Bearer`.
class PlanoraApiClient {
  PlanoraApiClient({Dio? dio, String? baseUrl})
      : baseUrl = baseUrl ?? _resolveBaseUrl(),
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl ?? _resolveBaseUrl(),
                // Render free-tier cold starts can take 25-45s on first request after idle.
                connectTimeout: const Duration(seconds: 45),
                receiveTimeout: const Duration(seconds: 75),
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (FirebaseBootstrap.isReady) {
            try {
              final token = await FirebaseAuth.instance.currentUser?.getIdToken();
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              }
            } catch (_) {
              // Proceed without header if token refresh fails; server handles 401 cleanly.
            }
          }
          handler.next(options);
        },
      ),
    );
  }

  final String baseUrl;
  final Dio _dio;

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String _resolveBaseUrl() {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:4000';
    }
    return 'http://localhost:4000';
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: queryParameters,
      );
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    required Map<String, dynamic> body,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        path,
        data: body,
        cancelToken: cancelToken,
      );
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<Map<String, dynamic>> deleteJson(String path) async {
    try {
      final response = await _dio.delete<Map<String, dynamic>>(path);
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Streams newline-delimited JSON (NDJSON) events from `/api/v1/ai/chat/stream`.
  /// Supports real-time backend status progress and immediate cancellation via CancelToken.
  Stream<Map<String, dynamic>> postNdjsonStream(
    String path, {
    required Map<String, dynamic> body,
    CancelToken? cancelToken,
  }) async* {
    try {
      final response = await _dio.post<ResponseBody>(
        path,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: const {'Accept': 'application/x-ndjson, application/json'},
        ),
      );
      final bodyStream = response.data?.stream;
      if (bodyStream == null) return;

      final lineStream = bodyStream
          .map((bytes) => bytes.toList())
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lineStream) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          yield decoded;
        }
      }
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  ApiException _mapDioError(DioException e) {
    if (e.type == DioExceptionType.cancel) {
      return const ApiException(
        code: 'GENERATION_CANCELLED',
        message: 'Generation cancelled.',
        retryable: true,
      );
    }
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      final err = data['error'];
      if (err is Map<String, dynamic>) {
        return ApiException(
          code: (err['code'] as String?) ?? 'API_ERROR',
          message: (err['message'] as String?) ?? 'Request failed. Please retry.',
          retryable: (err['retryable'] as bool?) ?? true,
          statusCode: e.response?.statusCode,
        );
      }
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.receiveTimeout) {
      return ApiException(
        code: 'NETWORK_UNREACHABLE',
        message:
            'Could not reach the Planora backend server ($baseUrl). Please check your internet connection and try again.',
        retryable: true,
        statusCode: e.response?.statusCode,
      );
    }
    return ApiException(
      code: 'HTTP_ERROR',
      message: e.message ?? 'Unexpected network error.',
      retryable: true,
      statusCode: e.response?.statusCode,
    );
  }
}
