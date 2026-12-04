import 'package:material_ui/material_ui.dart';

class Cores {
  static const verde = Color(0xFF008069);
  static const verdeClaro = Color(0xFF25D366);
  static const fundo = Color(0xFFF0F2F5);
  static const lateral = Color(0xFFF7F8FA);
  static const chatFundo = Color(0xFFEFEAE2);
  static const balao = Color(0xFFFFFFFF);
  static const balaoAlerta = Color(0xFFFFEBEE);
  static const alerta = Color(0xFFD32F2F);
  static const lido = Color(0xFF53BDEB);
  static const textoSec = Color(0xFF667781);
  static const selecionado = Color(0xFFF0F2F5);
}

ThemeData temaClaro() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Cores.verde, surface: Colors.white),
      useMaterial3: true,
      fontFamily: 'Roboto',
      dividerColor: const Color(0xFFE9EDEF),
    );

/// Telas estreitas (celular): navegação embaixo e painéis empilhados.
bool ehCelular(BuildContext context) => MediaQuery.sizeOf(context).width < 720;
