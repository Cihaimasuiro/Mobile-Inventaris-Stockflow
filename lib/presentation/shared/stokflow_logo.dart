import 'package:material_ui/material_ui.dart';

/// Logo resmi StokFlow UMKM (sumber vektor: `docs/image.svg`).
class StokflowLogo extends StatelessWidget {
  const StokflowLogo({this.size = 40, this.semanticLabel = 'Logo StokFlow', super.key});

  static const String assetPath = 'assets/images/stokflow_logo.png';

  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
    );
  }
}
