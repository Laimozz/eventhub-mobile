import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AuthForm { login, register }

/// Transient submission feedback only; authentication remains in AuthState.
class AuthFormState {
  const AuthFormState(
      {this.form, this.busy = false, this.message, this.fields = const {}});
  final AuthForm? form;
  final bool busy;
  final String? message;
  final Map<String, String> fields;
}

final authFormStateProvider =
    StateProvider<AuthFormState>((_) => const AuthFormState());
