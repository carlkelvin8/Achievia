// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:achievia/domain/entities/api/auth/user_entity.dart';
import 'package:injectable/injectable.dart';

import 'package:achievia/data/repositoryImpl/auth/user_repository_impl.dart';
import 'package:achievia/domain/entities/api/auth/signup_result.dart';

@injectable
class UserUseCase {
  final UserRepositoryImpl impl;
  UserUseCase({required this.impl});

  Future<UserEntity> getLogin(UserEntity entity) async =>
      await impl.loginRepository(entity);

  Future<SignupResult> getSignup(UserEntity entity) async =>
      await impl.signUpRepository(entity);

  Future<bool> signInWithGoogle() async => await impl.signInWithGoogle();

  Future<UserEntity> getProfile(String token) async =>
      await impl.getProfile(token);

  Future<void> sendResetPasswordToEmail(String email) async =>
      await impl.sendResetEmail(email);

  Future<void> validateOtp(String code, String email) async =>
      await impl.validateOtp(code, email);

  Future<void> changePassword(String password) async =>
      await impl.changePassword(password);
}
