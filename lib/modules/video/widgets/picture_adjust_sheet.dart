import 'package:flutter/material.dart';

import 'package:yuanying/common/widgets/bottom_sheet_drag_handle.dart';
import 'package:yuanying/common/widgets/resizable_sheet_drag_handle.dart';
import 'package:yuanying/plugin/pl_player/models/picture_adjust.dart';
import 'package:yuanying/plugin/pl_player/models/picture_adjust_preset.dart';
import 'package:yuanying/plugin/pl_player/player_pref.dart';

class PictureAdjustSheet extends StatefulWidget {
  const PictureAdjustSheet({
    super.key,
    required this.initialValue,
    required this.initialPresets,
    required this.supportsGamma,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onSavePreset,
    required this.onDeletePreset,
  });

  final PictureAdjust initialValue;
  final List<PictureAdjustPreset> initialPresets;
  final bool supportsGamma;
  final ValueChanged<PictureAdjust> onChanged;
  final ValueChanged<PictureAdjust> onChangeEnd;
  final PictureAdjustPreset Function(String name, PictureAdjust adjust)
  onSavePreset;
  final void Function(String id) onDeletePreset;

  static const double initialSize = 0.65;
  static const double minSize = 0.4;
  static const double maxSize = 0.85;

  @override
  State<PictureAdjustSheet> createState() => _PictureAdjustSheetState();
}

class _PictureAdjustSheetState extends State<PictureAdjustSheet> {
  late PictureAdjust _value;
  late List<PictureAdjustPreset> _presets;
  String? _selectedPresetId;
  bool _managingPresets = false;
  final _sheetController = DraggableScrollableController();

  @override
  void initState() {
    super.initState();
    _value = widget.initialValue;
    _presets = List<PictureAdjustPreset>.of(widget.initialPresets);
    _selectedPresetId = _matchingPresetId(_value);
  }

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  void _update(PictureAdjust value) {
    setState(() {
      _value = value;
      _selectedPresetId = _matchingPresetId(value);
    });
    widget.onChanged(value);
  }

  void _commit() => widget.onChangeEnd(_value);

  void _reset() {
    _update(PictureAdjust.none);
    _commit();
  }

  String? _matchingPresetId(PictureAdjust value) {
    if (value == PictureAdjustPreset.defaultPreset.adjust) {
      return PictureAdjustPreset.defaultId;
    }
    for (final preset in _presets) {
      if (preset.adjust == value) return preset.id;
    }
    return null;
  }

  void _applyPreset(PictureAdjustPreset preset) {
    setState(() {
      _value = preset.adjust;
      _selectedPresetId = preset.id;
    });
    widget.onChanged(preset.adjust);
    widget.onChangeEnd(preset.adjust);
  }

  String _nextPresetName() {
    final names = _presets.map((e) => e.name).toSet();
    var index = 1;
    while (names.contains('预设 $index')) {
      index++;
    }
    return '预设 $index';
  }

  Future<void> _saveCurrentPreset() async {
    var name = _nextPresetName();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('保存画面预设'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 24,
          decoration: const InputDecoration(
            labelText: '预设名称',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => name = value.trim(),
          onFieldSubmitted: (_) => Navigator.pop(context, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (confirmed != true || name.isEmpty || !mounted) return;

    final preset = widget.onSavePreset(name, _value);
    setState(() {
      _presets = [..._presets, preset];
      _selectedPresetId = preset.id;
      _managingPresets = false;
    });
  }

  Future<void> _deletePreset(PictureAdjustPreset preset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除画面预设'),
        content: Text('确定删除“${preset.name}”吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    widget.onDeletePreset(preset.id);
    setState(() {
      _presets = _presets.where((item) => item.id != preset.id).toList();
      if (_selectedPresetId == preset.id) {
        _selectedPresetId = _matchingPresetId(_value);
      }
    });
  }

  Widget _buildPresetSection(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '预设',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${_presets.length}/${PlayerPref.pictureAdjustPresetLimit}',
              style: TextStyle(fontSize: 11, color: colorScheme.outline),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed:
                  _value.isNeutral ||
                      _presets.length >= PlayerPref.pictureAdjustPresetLimit
                  ? null
                  : _saveCurrentPreset,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('保存当前'),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: _presets.isEmpty
                  ? null
                  : () => setState(
                      () => _managingPresets = !_managingPresets,
                    ),
              child: Text(_managingPresets ? '完成' : '管理'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _PresetChip(
                preset: PictureAdjustPreset.defaultPreset,
                selected: _selectedPresetId == PictureAdjustPreset.defaultId,
                onPressed: () => _applyPreset(
                  PictureAdjustPreset.defaultPreset,
                ),
              ),
              for (final preset in _presets) ...[
                const SizedBox(width: 8),
                _PresetChip(
                  preset: preset,
                  selected: _selectedPresetId == preset.id,
                  onPressed: () => _applyPreset(preset),
                  onDeleted: _managingPresets
                      ? () => _deletePreset(preset)
                      : null,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: PictureAdjustSheet.initialSize,
      minChildSize: PictureAdjustSheet.minSize,
      maxChildSize: PictureAdjustSheet.maxSize,
      expand: false,
      builder: (context, scrollController) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(12),
            ),
          ),
          child: Column(
            children: [
              ResizableSheetDragHandle(
                controller: _sheetController,
                minSize: PictureAdjustSheet.minSize,
                maxSize: PictureAdjustSheet.maxSize,
              ),
              const SizedBox(height: BottomSheetLayout.contentGap),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '画面调节',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _value.isNeutral ? null : _reset,
                      child: const Text('复位'),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
                  children: [
                    _PictureSlider(
                      label: '亮度',
                      value: _value.brightness,
                      onChanged: (value) =>
                          _update(_value.copyWith(brightness: value)),
                      onChangeEnd: (_) => _commit(),
                    ),
                    _PictureSlider(
                      label: '对比度',
                      value: _value.contrast,
                      onChanged: (value) =>
                          _update(_value.copyWith(contrast: value)),
                      onChangeEnd: (_) => _commit(),
                    ),
                    _PictureSlider(
                      label: '饱和度',
                      value: _value.saturation,
                      onChanged: (value) =>
                          _update(_value.copyWith(saturation: value)),
                      onChangeEnd: (_) => _commit(),
                    ),
                    _PictureSlider(
                      label: '色相',
                      value: _value.hue,
                      onChanged: (value) =>
                          _update(_value.copyWith(hue: value)),
                      onChangeEnd: (_) => _commit(),
                    ),
                    _PictureSlider(
                      label: '伽马',
                      value: _value.gamma,
                      enabled: widget.supportsGamma,
                      onChanged: (value) =>
                          _update(_value.copyWith(gamma: value)),
                      onChangeEnd: (_) => _commit(),
                    ),
                    if (!widget.supportsGamma)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                        child: Text(
                          '当前 FVP 内核不支持伽马调节，切换 media-kit 后可使用。',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.outline,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '0 表示原始画面。这里的亮度调节的是视频画面，不是系统屏幕亮度。',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildPresetSection(colorScheme),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.onPressed,
    this.onDeleted,
  });

  final PictureAdjustPreset preset;
  final bool selected;
  final VoidCallback onPressed;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final chip = InputChip(
      label: Text(preset.name),
      selected: selected,
      showCheckmark: true,
      onPressed: onPressed,
      onDeleted: onDeleted,
      deleteIcon: onDeleted == null ? null : const Icon(Icons.close, size: 16),
    );
    return preset.isDefault ? Tooltip(message: '系统预设，不可删除', child: chip) : chip;
  }
}

class _PictureSlider extends StatelessWidget {
  const _PictureSlider({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
    this.enabled = true,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: enabled ? colorScheme.onSurface : colorScheme.outline,
              ),
            ),
          ),
          Expanded(
            child: Slider(
              value: value.toDouble(),
              min: PictureAdjust.minValue.toDouble(),
              max: PictureAdjust.maxValue.toDouble(),
              divisions: PictureAdjust.maxValue - PictureAdjust.minValue,
              onChanged: enabled ? (raw) => onChanged(raw.round()) : null,
              onChangeEnd: enabled ? (raw) => onChangeEnd(raw.round()) : null,
            ),
          ),
          SizedBox(
            width: 48,
            child: Text(
              value > 0 ? '+$value' : '$value',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                color: enabled
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.outline,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
