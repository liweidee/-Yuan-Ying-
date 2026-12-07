import 'package:yuanying/plugin/pl_player/models/picture_adjust.dart';

class PictureAdjustPreset {
  const PictureAdjustPreset({
    required this.id,
    required this.name,
    required this.adjust,
  });

  static const String defaultId = 'default';
  static const PictureAdjustPreset defaultPreset = PictureAdjustPreset(
    id: defaultId,
    name: '默认',
    adjust: PictureAdjust.none,
  );

  final String id;
  final String name;
  final PictureAdjust adjust;

  bool get isDefault => id == defaultId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    ...adjust.toJson(),
  };

  static PictureAdjustPreset? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final id = json['id']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    if (id.isEmpty || id == defaultId || name.isEmpty) return null;
    return PictureAdjustPreset(
      id: id,
      name: name,
      adjust: PictureAdjust.fromJson(json),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PictureAdjustPreset &&
        other.id == id &&
        other.name == name &&
        other.adjust == adjust;
  }

  @override
  int get hashCode => Object.hash(id, name, adjust);
}
