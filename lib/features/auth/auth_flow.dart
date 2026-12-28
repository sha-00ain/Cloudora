import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../home/home_shell.dart';
import 'code_screen.dart';
import 'extra_screens.dart';
import 'password_screen.dart';
import 'phone_screen.dart';
import 'welcome_screen.dart';
import 'widgets/auth_widgets.dart';

/// Chooses the screen for the current authentication state. Navigation is
/// state-driven: the gateway decides the step, the UI never guesses.
class AuthFlow extends StatefulWidget {
  const AuthFlow({super.key});

  @override
  State<AuthFlow> createState() => _AuthFlowState();
}

class _AuthFlowState extends State<AuthFlow> {
  // The welcome screen is a local, purely presentational step in front of
  // the phone-number state.
  var _showPhone = false;
  var _signUp = false;

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.of(context).auth;
    final l = AppLocalizations.of(context);

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final state = auth.state;
        if (state is AuthAuthorized || state is AuthLoggingOut) {
          _showPhone = false;
        }
        final error = auth.error;

        final accounts = AppScope.of(context).accounts;
        final adding =
            accounts?.isAddingNew == true &&
            state is! AuthAuthorized &&
            state is! AuthLoggingOut;
        final page = switch (state) {
          AuthInitializing() => LoadingPage(label: l.initializing),
          AuthNotConfigured() => MessagePage(
            icon: Icons.key_off_outlined,
            title: l.notConfiguredTitle,
            body: l.notConfiguredBody,
          ),
          AuthStartupFailed(:final failure) => MessagePage(
            icon: Icons.error_outline,
            title: l.startupFailedTitle,
            body: failureMessage(l, failure),
            actionLabel: l.tryAgain,
            onAction: auth.busy ? null : auth.start,
          ),
          AuthWaitingForPhone() =>
            _showPhone
                ? PhoneScreen(signUp: _signUp)
                : WelcomeScreen(
                    onCancel: AppScope.of(context).accounts?.isAddingNew == true
                        ? AppScope.of(context).accounts!.cancelAdd
                        : null,
                    onConnect: () => setState(() {
                      _signUp = false;
                      _showPhone = true;
                    }),
                    onSignUp: () => setState(() {
                      _signUp = true;
                      _showPhone = true;
                    }),
                  ),
          AuthWaitingForCode() => CodeScreen(info: state),
          AuthWaitingForPassword() => PasswordScreen(info: state),
          AuthWaitingForEmail() => const EmailScreen(),
          AuthWaitingForEmailCode() => EmailCodeScreen(info: state),
          AuthWaitingForQr() => QrScreen(info: state),
          AuthWaitingForRegistration() => const RegistrationScreen(),
          AuthUnsupportedStep() => MessagePage(
            icon: Icons.info_outline,
            title: l.unsupportedTitle,
            body: l.unsupportedBody,
            actionLabel: l.tryAgain,
            onAction: auth.busy ? null : auth.cancelLogin,
            failureText: error == null ? null : failureMessage(l, error),
          ),
          AuthAuthorized() => const HomeShell(),
          AuthLoggingOut() => LoadingPage(label: l.loggingOut),
          AuthSessionEnded() => MessagePage(
            icon: Icons.logout,
            title: l.sessionEndedTitle,
            body: l.sessionEndedBody,
            actionLabel: l.signInAgain,
            onAction: auth.busy ? null : auth.start,
          ),
        };
        if (!adding) return page;
        // While adding an account every step can go back to the current one.
        return Stack(
          children: [
            page,
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton.filledTonal(
                    key: const Key('account-add-back'),
                    tooltip: l.accountBack,
                    icon: const Icon(Icons.arrow_back),
                    onPressed: accounts!.cancelAdd,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
