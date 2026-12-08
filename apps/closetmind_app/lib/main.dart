import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/wardrobe_repository.dart';
import 'data/services/server_config_store.dart';
import 'ui/core/theme/closet_colors.dart';
import 'ui/core/theme/closet_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final serverConfigStore = FileServerConfigStore();
  var savedBaseUrl = kAllowServerUrlOverride
      ? await serverConfigStore.loadBaseUrl()
      : null;
  if (savedBaseUrl != null && ServerUrlParser.isPrivateLanUrl(savedBaseUrl)) {
    await serverConfigStore.clearBaseUrl();
    savedBaseUrl = null;
  }

  var firebaseReady = false;
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
  } catch (_) {
    firebaseReady = false;
  }

  if (!firebaseReady) {
    runApp(const _FirebaseSetupMissingApp());
    return;
  }

  runApp(
    ClosetMindApp(
      authRepository: FirebaseAuthRepository(),
      wardrobeRepository: FirestoreWardrobeRepository(),
      serverConfigStore: serverConfigStore,
      initialServerBaseUrl: savedBaseUrl,
      warmUpServerOnStart: true,
    ),
  );
}

class _FirebaseSetupMissingApp extends StatelessWidget {
  const _FirebaseSetupMissingApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClosetMind',
      debugShowCheckedModeBanner: false,
      theme: ClosetTheme.light(),
      home: Builder(
        builder: (context) {
          final colors = context.closetColors;
          final textTheme = Theme.of(context).textTheme;
          return Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chưa nạp cấu hình Firebase Android',
                          style: textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Hãy đặt file google-services.json của project closetmind-9980c vào thư mục android/app/ rồi chạy lại ứng dụng.',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.warmUmber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
