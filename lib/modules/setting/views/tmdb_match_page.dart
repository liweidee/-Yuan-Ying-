// lib/modules/setting/views/tmdb_match_page.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanying/common/widgets/main_bottom_bar_insets.dart';
import 'package:yuanying/core/theme/style.dart';
import 'package:yuanying/modules/setting/controllers/tmdb_config_controller.dart';
import 'package:yuanying/modules/setting/widgets/setting_text_styles.dart';

class TmdbMatchPage extends StatefulWidget {
  const TmdbMatchPage({super.key});

  @override
  State<TmdbMatchPage> createState() => _TmdbMatchPageState();
}

class _TmdbMatchPageState extends State<TmdbMatchPage> {
  final controller = Get.find<TmdbConfigController>();
  String _searchQuery = '';
  late List<Map<String, dynamic>> _filteredSites;

  @override
  void initState() {
    super.initState();
    _filteredSites = controller.getSites();
  }

  void _filterSites(String query) {
    setState(() {
      _searchQuery = query;
      if (query.isEmpty) {
        _filteredSites = controller.getSites();
      } else {
        _filteredSites = controller.getSites().where((site) {
          final name = site['name']?.toString() ?? '';
          return name.toLowerCase().contains(query.toLowerCase());
        }).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final enabledCount = controller.getEnabledCount();
    final totalCount = controller.getSites().length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('站源 TMDB 匹配'),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, color: colorScheme.onSurface),
          onPressed: () => Get.back(),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(Style.safeSpace),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: _filterSites,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      hintText: '搜索站源名称...',
                      hintStyle: TextStyle(color: colorScheme.outline),
                      prefixIcon: Icon(
                        Icons.search,
                        color: colorScheme.outline,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: colorScheme.surfaceContainerHighest
                          .withOpacity(0.3),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$enabledCount / $totalCount',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                Style.safeSpace,
                0,
                Style.safeSpace,
                MainBottomBarInsets.standaloneContentPadding(context),
              ),
              itemCount: _filteredSites.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: Style.cardSpace),
              itemBuilder: (context, index) {
                final site = _filteredSites[index];
                final key = site['key']?.toString() ?? '';
                final name = site['name']?.toString() ?? '未命名';
                final isEnabled = controller.isSiteEnabled(key);

                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: Style.mdRadius),
                  color: colorScheme.surface,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: SettingTextStyles.itemTitle(theme),
                          ),
                        ),
                        Switch(
                          value: isEnabled,
                          onChanged: (v) async {
                            await controller.setSiteEnabled(key, v);
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
