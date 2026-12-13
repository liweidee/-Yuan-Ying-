import 'package:html/parser.dart' as html_parser;

class HikerManualCategory {
  const HikerManualCategory({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.sections,
  });

  final String id;
  final String name;
  final String assetPath;
  final List<HikerManualSection> sections;
}

class HikerManualSection {
  const HikerManualSection({
    required this.title,
    required this.records,
  });

  final String title;
  final List<String> records;

  String get searchableText => '$title\n${records.map(_plainText).join('\n')}';
}

class HikerManualSearchHit {
  const HikerManualSearchHit({
    required this.category,
    required this.section,
  });

  final HikerManualCategory category;
  final HikerManualSection section;
}

class HikerManualCatalog {
  const HikerManualCatalog(this.categories);

  final List<HikerManualCategory> categories;

  int get sectionCount =>
      categories.fold(0, (total, category) => total + category.sections.length);

  int get recordCount => categories.fold(
    0,
    (total, category) =>
        total +
        category.sections.fold(
          0,
          (subtotal, section) => subtotal + section.records.length,
        ),
  );

  List<HikerManualSearchHit> search(String query) {
    final keyword = query.trim().toLowerCase();
    if (keyword.isEmpty) return const [];
    return [
      for (final category in categories)
        for (final section in category.sections)
          if (section.searchableText.toLowerCase().contains(keyword))
            HikerManualSearchHit(category: category, section: section),
    ];
  }
}

String _plainText(String value) {
  if (!value.contains('<')) return value;
  final fragment = html_parser.parseFragment(value);
  return fragment.text ?? '';
}
