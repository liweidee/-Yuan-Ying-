class HikerBuiltinAsset {
  const HikerBuiltinAsset({
    required this.assetPath,
    required this.bytes,
    required this.sha256,
  });

  final String assetPath;
  final int bytes;
  final String sha256;
}

abstract final class HikerBuiltinAssets {
  static const hikerUrl = HikerBuiltinAsset(
    assetPath: 'assets/hiker/Hikerurl.compat.js',
    bytes: 18366,
    sha256: 'ea2455308ec248560e4fbdf597b515099b551812d85ab25d881c3741c8e9d531',
  );

  static const plugin = HikerBuiltinAsset(
    assetPath: 'assets/hiker/plugin.js',
    bytes: 31348,
    sha256: '86273e38d8f14acea13265315fb27c52ec1e6305267d7bd53a207d71f22e5c2d',
  );

  static const originalHikerUrl = HikerBuiltinAsset(
    assetPath: 'assets/hiker/Hikerurl.js',
    bytes: 18370,
    sha256: 'a64ce842afbc86acc47efb840f624b0aa6a08f61f8b0214d3f4d05aa8a39737b',
  );
}
