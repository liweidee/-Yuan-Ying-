import 'package:flutter/material.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule_template.dart';
import 'package:yuanying/modules/hiker/widgets/hiker_bottom_sheet.dart';

Future<HikerRuleTemplate?> showHikerRuleTemplateSheet(
  BuildContext context,
) {
  return showHikerAdaptiveBottomSheet<HikerRuleTemplate>(
    context: context,
    builder: (context) => HikerRuleTemplateSheet(
      templates: HikerRuleTemplate.builtIns,
    ),
  );
}

class HikerRuleTemplateSheet extends StatelessWidget {
  const HikerRuleTemplateSheet({
    super.key,
    required this.templates,
  });

  final List<HikerRuleTemplate> templates;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '规则模板',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '应用后会覆盖模板对应的规则字段，可在不同模板之间直接切换。',
              textAlign: TextAlign.left,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          itemCount: templates.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final template = templates[index];
            return Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              color: colors.surfaceContainerHigh.withValues(alpha: .45),
              child: ListTile(
                leading: Icon(
                  template.id == 'code-block'
                      ? Icons.code_rounded
                      : Icons.article_outlined,
                ),
                title: Text(template.name),
                subtitle: Text(template.description),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, template),
              ),
            );
          },
        ),
      ],
    );
  }
}
