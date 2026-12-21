enum HikerImportSource { clipboard, file, link }

class HikerImportRequest {
  const HikerImportRequest({
    required this.source,
    this.text = '',
    this.filePath = '',
  });

  final HikerImportSource source;
  final String text;
  final String filePath;
}
