import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../../src/rust/api.dart' as rust_api;

/// Stable error envelope shown by feature pages.
class EngineFailure implements Exception {
  const EngineFailure({required this.code, required this.message});

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Converts bridge and runtime errors into reader-facing messages without
/// exposing raw exception details.
EngineFailure mapEngineFailure(
  Object error, {
  String fallback = '引擎操作暂时未能完成。',
}) {
  return switch (error) {
    EngineFailure failure => failure,
    rust_api.EngineError(:final code, :final message) => EngineFailure(
      code: code,
      message: message.isEmpty ? fallback : message,
    ),
    AnyhowException() => EngineFailure(
      code: 'engine.failed',
      message: fallback,
    ),
    _ => EngineFailure(code: 'engine.unavailable', message: fallback),
  };
}
