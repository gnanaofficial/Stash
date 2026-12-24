import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

enum Unlock {
  ok,
  cancelled,

  /// Too many wrong tries; the phone wants its PIN first.
  lockedOut,

  /// The phone has no fingerprint, face, PIN or pattern set up.
  notSetUp,
}

/// The phone's own fingerprint, face or PIN check. Tests replace it.
class BiometricService {
  final _auth = LocalAuthentication();

  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<Unlock> unlock(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        // The phone's PIN also works, so a wet finger locks nobody out.
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? Unlock.ok : Unlock.cancelled;
    } on LocalAuthException catch (e) {
      debugPrint('[Unlock] ${e.code}');
      return switch (e.code) {
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          Unlock.lockedOut,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricHardware =>
          Unlock.notSetUp,
        _ => Unlock.cancelled,
      };
    } catch (e) {
      debugPrint('[Unlock] $e');
      return Unlock.cancelled;
    }
  }
}

final biometricProvider = Provider((_) => BiometricService());
