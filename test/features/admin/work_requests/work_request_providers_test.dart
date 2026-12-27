import 'dart:async';
import 'dart:io';

import 'package:delwaqty/features/admin/presentation/providers/admin_read_response.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RpcClient extends Fake implements SupabaseClient {
  _RpcClient(this.responses, {this.onCall});

  final Map<String, Object?> responses;
  final Object? Function(String fn, int attempt)? onCall;
  final calls = <String>[];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    calls.add(fn);
    final attempt = calls.where((call) => call == fn).length;
    final response = onCall?.call(fn, attempt) ?? responses[fn];
    if (response case _RpcFailure(:final error)) {
      return _RpcResponse<T>.failed(error);
    }
    return _RpcResponse<T>(response as T);
  }
}

class _RpcFailure {
  const _RpcFailure(this.error);

  final Object error;
}

class _RpcResponse<T> extends Fake implements PostgrestFilterBuilder<T> {
  _RpcResponse(this.value) : error = null;
  _RpcResponse.failed(Object this.error) : value = null;

  final T? value;
  final Object? error;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => (error == null ? Future<T>.value(value as T) : Future<T>.error(error!))
      .then(onValue, onError: onError);
}

void main() {
  test('work request refusal is an error, not an empty list', () async {
    final client = _RpcClient({
      'list_work_requests': {'ok': false, 'code': 'NOT_AUTHORIZED'},
    });
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    final error = Completer<void>();
    final request = container.listen(workRequestsProvider('pending'), (
      previous,
      next,
    ) {
      if (next.hasError) error.completeError(next.error!, next.stackTrace!);
    }, fireImmediately: true);
    addTearDown(request.close);
    await expectLater(error.future, throwsA(isA<FormatException>()));
    expect(client.calls, ['list_work_requests']);
  });

  test('ID verification refusal is an error, not an empty list', () async {
    final client = _RpcClient({
      'list_id_verifications': {'ok': false, 'code': 'NOT_AUTHORIZED'},
    });
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    final error = Completer<void>();
    final request = container.listen(idVerificationsProvider('pending'), (
      previous,
      next,
    ) {
      if (next.hasError) error.completeError(next.error!, next.stackTrace!);
    }, fireImmediately: true);
    addTearDown(request.close);
    await expectLater(error.future, throwsA(isA<FormatException>()));
    expect(client.calls, ['list_id_verifications']);
  });

  test(
    'admin read retry policy stops refusals but retries transport errors',
    () {
      expect(retryUnlessRefused(0, const FormatException('refused')), isNull);
      expect(
        retryUnlessRefused(
          0,
          const PostgrestException(message: 'Forbidden', code: '42501'),
        ),
        isNull,
      );
      expect(
        retryUnlessRefused(0, const SocketException('network disconnected')),
        const Duration(milliseconds: 200),
      );
    },
  );

  test('a transient transport failure retries and then returns data', () async {
    final client = _RpcClient(
      const {},
      onCall: (_, attempt) => attempt == 1
          ? const _RpcFailure(SocketException('network disconnected'))
          : <Object?>[],
    );
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    final result = Completer<List<Map<String, dynamic>>>();
    final request = container.listen(workRequestsProvider('pending'), (
      previous,
      next,
    ) {
      if (next.hasValue && !result.isCompleted) {
        result.complete(next.requireValue);
      }
    }, fireImmediately: true);
    addTearDown(request.close);

    expect(await result.future.timeout(const Duration(seconds: 4)), isEmpty);
    expect(client.calls, ['list_work_requests', 'list_work_requests']);
  });

  test('an actual empty row list stays empty in both providers', () async {
    final client = _RpcClient({
      'list_work_requests': <Object?>[],
      'list_id_verifications': <Object?>[],
    });
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    expect(
      await container.read(workRequestsProvider('pending').future),
      isEmpty,
    );
    expect(
      await container.read(idVerificationsProvider('pending').future),
      isEmpty,
    );
  });
}
