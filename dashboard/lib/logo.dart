import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Logo do MonitorIA (o mesmo desenho do ícone do app).
class Logo extends StatelessWidget {
  final double tamanho;
  const Logo({super.key, this.tamanho = 32});

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/logo.png', width: tamanho, height: tamanho, filterQuality: FilterQuality.medium);
}

/// Versão do app (vem do `version:` do pubspec.yaml, gravada no build).
final Future<String> versaoApp = PackageInfo.fromPlatform()
    .then((i) => 'v${i.version} (build ${i.buildNumber})')
    .catchError((_) => '');
