import 'package:closetmind_app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../helpers/fake_repositories.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('LoginScreen validates email/password and supports Google Sign-In', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authRepo = FakeAuthRepository();
    final wardrobeRepo = InMemoryWardrobeRepository();

    addTearDown(() {
      authRepo.dispose();
      wardrobeRepo.dispose();
    });

    await tester.pumpWidget(
      ClosetMindApp(
        authRepository: authRepo,
        wardrobeRepository: wardrobeRepo,
        weatherClient: FakeWeatherClient(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tiếp tục với Google'), findsOneWidget);
    expect(find.text('Đăng nhập bằng email'), findsOneWidget);

    // Invalid empty email submission shows Vietnamese validation errors.
    final submitBtn = find.byKey(const Key('login_email_submit'));
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    expect(find.text('Vui lòng nhập địa chỉ email hợp lệ.'), findsOneWidget);
    expect(find.text('Mật khẩu cần tối thiểu 6 ký tự.'), findsOneWidget);

    // Tapping Google sign-in navigates into the Closet tab.
    final googleBtn = find.text('Tiếp tục với Google');
    await tester.ensureVisible(googleBtn);
    await tester.tap(googleBtn);
    await tester.pumpAndSettle();

    expect(authRepo.googleSignInCalls, 1);
    expect(find.byKey(const Key('walkin_cabinet_top')), findsOneWidget);
    expect(find.text('Tủ đồ của bạn đang trống'), findsOneWidget);
  });
}
