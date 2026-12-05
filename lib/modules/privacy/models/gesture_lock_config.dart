class GestureLockConfig {
  const GestureLockConfig({
    this.enabled = false,
    this.salt = '',
    this.hash = '',
    this.hashVersion = 0,
  });

  final bool enabled;
  final String salt;
  final String hash;
  final int hashVersion;

  bool get hasPattern => salt.isNotEmpty && hash.isNotEmpty;

  GestureLockConfig copyWith({
    bool? enabled,
  }) {
    return GestureLockConfig(
      enabled: enabled ?? this.enabled,
      salt: salt,
      hash: hash,
      hashVersion: hashVersion,
    );
  }
}
