import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/customer/id_verification/data/id_verification_repository.dart';

/// The signed-in member's own verification status (578). Drives the
/// profile status item and the submit sheet.
final idVerificationStatusProvider =
    FutureProvider.autoDispose<IdVerificationRecord>(
      (ref) => ref.watch(idVerificationRepositoryProvider).myStatus(),
    );
