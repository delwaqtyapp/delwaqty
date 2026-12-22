import 'package:delwaqty/core/errors/exceptions.dart';

/// How long a customer-path read may stay unanswered before it is a failure
/// the customer can see.
///
/// One number, in one place, because the same read backs the home screen, the
/// store page, the cart and the checkout: two values would make the same stall
/// look like a slow screen on one surface and a broken one on another.
///
/// 20 seconds, for three reasons. A village connection that is slow rather
/// than dead still answers inside it: these reads are a single PostgREST
/// select or one RPC, and a 3G round trip with a retransmission is seconds,
/// not tens of seconds, so the honest-but-slow customer is never turned into
/// an error. A dead connection is otherwise minutes, because a TCP handshake
/// into a black hole is retried by the OS for around two minutes - which is
/// why the spinner read as permanent rather than as slow. And the customer's
/// patience is shorter than the OS's: by roughly twenty seconds he has
/// already decided the app is broken, so the error with a retry has to be on
/// screen by then, not two minutes later.
const Duration kCustomerReadTimeout = Duration(seconds: 20);

extension CustomerReadTimeout<T> on Future<T> {
  /// The same read, bounded. A read that never answers completes with the
  /// app's [TimeoutException] instead of hanging; that is the type
  /// `appErrorMessage` classifies as `AppErrorKind.timeout` and renders as
  /// "the request took too long, try again" - which is how a customer tells a
  /// slow connection from a broken one.
  ///
  /// Callers that catch everything and rethrow a `ServerException` must let
  /// this through (`on TimeoutException { rethrow; }`), or the sentence the
  /// customer reads is "something went wrong on our side" for a network that
  /// never answered.
  Future<T> withCustomerReadTimeout({Duration limit = kCustomerReadTimeout}) {
    return timeout(
      limit,
      onTimeout: () => throw TimeoutException(
        message: 'customer read unanswered after ${limit.inSeconds}s',
      ),
    );
  }
}
