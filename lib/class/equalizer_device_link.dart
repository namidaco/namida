class EqualizerDeviceLink {
  final String presetName;

  /// null for system default, and for old desktop links until that device plays again.
  final String? deviceName;

  const EqualizerDeviceLink({
    required this.presetName,
    required this.deviceName,
  });

  EqualizerDeviceLink copyWith({String? presetName, String? deviceName}) {
    return EqualizerDeviceLink(presetName: presetName ?? this.presetName, deviceName: deviceName ?? this.deviceName);
  }

  static EqualizerDeviceLink? fromMap(Map<String, dynamic> map) {
    final presetName = map['preset'];
    final deviceName = map['device'];
    if (presetName is! String) return null;
    return EqualizerDeviceLink(presetName: presetName, deviceName: deviceName is String ? deviceName : null);
  }

  Map<String, dynamic> toMap() => {
    'preset': presetName,
    'device': ?deviceName,
  };
}
