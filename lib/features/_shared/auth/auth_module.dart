import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/email_confirmation_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/forgot_password_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/pending_verification_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/reset_password_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/terms_of_service_page.dart';

class AuthModule extends FeatureModule {
  @override
  String get id => 'auth';

  @override
  String name(BuildContext context) => 'Auth';

  @override
  IconData? get icon => Icons.login;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 3;

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/login',
      name: 'login',
      builder: (context, state) => const LoginPage(),
    ),
    GoRoute(
      path: '/register',
      name: 'register',
      builder: (context, state) => const RegisterPage(),
    ),
    GoRoute(
      path: '/email-confirmation',
      name: 'email-confirmation',
      redirect: (context, state) {
        final email = state.extra;
        if (email is! String || email.isEmpty) return '/register';
        return null;
      },
      builder: (context, state) => EmailConfirmationPage(
        email: state.extra as String,
        onConfirm: () => context.go('/login'),
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/register');
          }
        },
      ),
    ),
    GoRoute(
      path: '/forgot-password',
      name: 'forgot-password',
      builder: (context, state) => const ForgotPasswordPage(),
    ),
    GoRoute(
      path: '/reset-password',
      name: 'reset-password',
      builder: (context, state) => const ResetPasswordPage(),
    ),
    GoRoute(
      path: '/terms',
      name: 'auth-terms',
      builder: (context, state) => const TermsOfServicePage(),
    ),
    GoRoute(
      path: '/pending-verification',
      name: 'pending-verification',
      builder: (context, state) => const PendingVerificationPage(),
    ),
  ];
}
