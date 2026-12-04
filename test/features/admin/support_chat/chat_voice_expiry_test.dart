import 'package:delwaqty/features/admin/support_chat/domain/repositories/chat_repository.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/chat_media_bubbles.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChatRepo extends Fake implements ChatRepository {
  var signedUrlCalls = 0;

  @override
  Future<String> signedUrl(String path) async {
    signedUrlCalls++;
    return 'https://signed.test/audio-$signedUrlCalls.mp3';
  }
}

void main() {
  testWidgets('V1-091: tapping play mints a fresh signed URL', (
    tester,
  ) async {
    final repo = _FakeChatRepo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ChatAudioMessage(path: 'voice/1.ogg', isMe: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // initState minted once so the bubble looks playable.
    expect(repo.signedUrlCalls, 1);
    expect(find.byType(ChatAudioMessage), findsOneWidget);

    // The tap must mint AGAIN: the initState URL expires after 1h, so
    // playing it later would play a dead URL. (The native player is absent
    // in tests, so playback itself fails after the mint — the mint is what
    // this test proves.)
    await tester.tap(find.byType(InkWell));
    await tester.pumpAndSettle();

    expect(repo.signedUrlCalls, 2);
    expect(find.byType(ChatAudioMessage), findsOneWidget);
  });
}
